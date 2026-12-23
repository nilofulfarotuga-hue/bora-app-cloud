-- PROPOSTA (missão vigias-painel-2026-12-23, BLOCO 4 — FALAR COM O ROBÔ). Quem aplica é a Claude.ai, fora das janelas
-- 11:30-14:30 e 18:30-22:30 (Lisboa). Depende da PROPOSTA_20261223_predio_bora_b1/b2 (agentes_estado.nome_visivel,
-- admin_predio_caminho) e da b1 desta missão (sentinela_casos).
--
-- O robô responde com dados do PRÓPRIO registo (o que fez, porque está parado, o que falhou, quanto custou), sem IA,
-- por esta função. Se for ordem ("faz", "trata", "corrige", "manda"), cria a tarefa no despacho e devolve o número.
-- O dono-do-painel também abre o ecrã pedido ("mostra as contas da Jyosmi" → /admin/acertos-semana com a loja).
-- Se não sabe, diz que não sabe (sabe=false): aí o painel pode perguntar ao Assistente IA do admin (Edge
-- admin-ai-assistant, o modelo mais barato já configurado), mas só dentro do limite diário robo_conversa_limite_dia.
-- O que mexe: função nova admin_robo_perguntar(text,text), função nova admin_robo_conversa_quota(), chave nova em
-- platform_settings (robo_conversa_limite_dia = 50, categoria 'robos', não é dinheiro). Nada de dinheiro.
-- Desfazer: drop function if exists public.admin_robo_perguntar(text,text), public.admin_robo_conversa_quota();
--   delete from public.platform_settings where key = 'robo_conversa_limite_dia';

set local lock_timeout = '2s';
set local statement_timeout = '20s';

insert into public.platform_settings (key, value, description, category)
values ('robo_conversa_limite_dia', '50'::jsonb, 'Quantas perguntas por dia o painel pode mandar à IA (falar com o robô). As respostas pelo registo do robô não contam.', 'robos')
on conflict (key) do nothing;

-- Quota do dia: quantas perguntas à IA já foram feitas hoje (admin_audit_log action='robo_conversa_ia') e o limite.
create or replace function public.admin_robo_conversa_quota()
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_lim integer; v_usadas integer; v_dia timestamptz;
begin
  if not coalesce(public.is_admin(), false) then raise exception 'só para administradores' using errcode = '42501'; end if;
  select coalesce((value #>> '{}')::int, 50) into v_lim from public.platform_settings where key = 'robo_conversa_limite_dia';
  v_dia := (date_trunc('day', now() at time zone 'Europe/Lisbon')) at time zone 'Europe/Lisbon';
  select count(*) into v_usadas from public.admin_audit_log where action = 'robo_conversa_ia' and created_at >= v_dia;
  return jsonb_build_object('limite', coalesce(v_lim, 50), 'usadas', v_usadas, 'pode_ia', v_usadas < coalesce(v_lim, 50));
end $$;
revoke all on function public.admin_robo_conversa_quota() from public, anon;
grant execute on function public.admin_robo_conversa_quota() to authenticated;

create or replace function public.admin_robo_perguntar(p_agente text, p_pergunta text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_admin record;
  q text := lower(translate(coalesce(p_pergunta, ''), 'áàâãéêíóôõúçÁÀÂÃÉÊÍÓÔÕÚÇ', 'aaaaeeiooooucAAAAEEIOOOUC'));
  a public.agentes_estado%rowtype;
  v_nome text; v_resp text := ''; v_tarefa bigint; v_abrir text; v_abrir_params jsonb; v_sabe boolean := true;
  v_estado jsonb; v_lugar jsonb; r record; v_loja record; v_n integer;
begin
  select * into v_admin from public._admin_op_guard();
  select * into a from public.agentes_estado where agente = p_agente;
  if not found then
    return jsonb_build_object('sabe', false, 'resposta', 'Não conheço o robô "' || coalesce(p_agente, '?') || '".');
  end if;
  v_nome := coalesce(a.nome_visivel, a.agente);

  -- o lugar dele no prédio (estado, último sinal, tarefa) — se a função existir
  begin
    v_estado := public.admin_predio_estado();
    select l into v_lugar from jsonb_array_elements(v_estado->'andares') an, jsonb_array_elements(an->'lugares') l where l->>'agente' = p_agente limit 1;
  exception when others then
    v_lugar := null;
  end;

  -- ORDEM: cria a tarefa no despacho e devolve o número
  if q ~ '\m(faz|faca|trata|tratar|corrige|corrigir|conserta|consertar|manda|mandar|vai|cria|criar|resolve|resolver|verifica|verificar|liga|ligar|publica|publicar)\M'
     and q !~ '\m(o que|porque|por que|quanto|quando|quem|como|mostra|abre)\M' then
    if a.fonte_sinal is distinct from 'corridas' and a.agente <> 'dono-do-painel' then
      v_resp := v_nome || ' é um robô automático: não recebe tarefas do despacho. Passo a tarefa ao chefe dele (' || coalesce(a.chefe, 'emerson') || ').';
    end if;
    insert into public.despacho (origem, para, tipo, prioridade, titulo, tarefa)
    values ('evento', case when a.fonte_sinal = 'corridas' then a.agente else coalesce(a.chefe, 'emerson') end, 'tarefa', 80,
            '[painel] ' || left(p_pergunta, 110), 'Ordem do Danilo pelo painel, dirigida a ' || v_nome || ': ' || p_pergunta)
    returning id into v_tarefa;
    insert into public.e2e_log (fluxo, passo, estado, detalhe, device)
    values ('painel-robo-conversa', 'ordem', 'ok', p_agente || ': ' || left(p_pergunta, 200) || ' → despacho ' || v_tarefa, 'painel');
    return jsonb_build_object('sabe', true, 'tarefa_id', v_tarefa,
             'resposta', trim(v_resp || ' Tarefa criada: número ' || v_tarefa || '. Quando acabar, o resultado fica na ficha e no separador Trabalhos.'));
  end if;

  -- ABRIR UM ECRÃ (dono do painel): "mostra as contas da Jyosmi", "abre os pedidos", "abre o prédio"
  if q ~ '\m(mostra|mostrar|abre|abrir|ver)\M' then
    if q ~ '\m(contas?|acertos?|dinheiro|pagamentos?)\M' then
      v_abrir := '/admin/acertos-semana';
      select id, name into v_loja from public.restaurants
       where q like '%' || lower(translate(split_part(name, ' ', 1), 'áàâãéêíóôõúçÁÀÂÃÉÊÍÓÔÕÚÇ', 'aaaaeeiooooucAAAAEEIOOOUC')) || '%'
         and length(split_part(name, ' ', 1)) >= 4 and is_partner limit 1;
      if v_loja.id is not null then
        v_abrir_params := jsonb_build_object('filtro', 'partner', 'loja_id', v_loja.id, 'loja', v_loja.name);
        v_resp := 'Abro as contas de ' || v_loja.name || ' (acertos da semana, só leitura).';
      else
        v_resp := 'Abro Dinheiro e acertos.';
      end if;
    elsif q ~ '\m(pedidos?|entregas?)\M' then v_abrir := '/admin/pedidos'; v_resp := 'Abro os pedidos ao vivo.';
    elsif q ~ '\m(predio|prédio|robos?|agentes?)\M' then v_abrir := '/admin/predio'; v_resp := 'Abro o prédio.';
    elsif q ~ '\m(casos?|erros?|avisos?|vigia)\M' then v_abrir := '/admin/casos'; v_resp := 'Abro os casos.';
    elsif q ~ '\m(estafetas?|entregadores?)\M' then v_abrir := '/admin/estafetas'; v_resp := 'Abro os estafetas.';
    elsif q ~ '\m(lojas?|parceiros?|restaurantes?)\M' then v_abrir := '/admin/parceiros'; v_resp := 'Abro as lojas.';
    end if;
    if v_abrir is not null then
      return jsonb_build_object('sabe', true, 'abrir', v_abrir, 'abrir_params', coalesce(v_abrir_params, '{}'::jsonb), 'resposta', v_resp);
    end if;
  end if;

  -- PORQUE ESTÁS PARADO / A DORMIR / DESLIGADO (antes de "o que fizeste": "porque estás desligado desde ontem" tem "ontem")
  if q ~ '\m(porque|por que|porquê|parad[oa]|dorm|desligad|sem sinal|nao trabalhas|não trabalhas)\M' then
    v_resp := v_nome || ': estado ' || coalesce(v_lugar->>'estado_cena', v_lugar->>'estado', case when a.ligado then 'ligado' else 'desligado' end) || '. ';
    if v_lugar ? 'motivo_dormir' and coalesce(v_lugar->>'motivo_dormir', '') <> '' then
      v_resp := v_resp || 'Motivo: ' || (v_lugar->>'motivo_dormir') || coalesce(' (há ' || (v_lugar->>'dias_dormir') || ' dias)', '') || '. ';
    end if;
    if not a.ligado then v_resp := v_resp || 'Estou desligado' || coalesce(' (' || a.nota || ')', '') || '. '; end if;
    if a.erro is not null then v_resp := v_resp || 'Último erro: ' || left(a.erro, 200) || '. '; end if;
    if a.horario is not null then v_resp := v_resp || 'Horário: ' || a.horario || '. '; end if;
    v_resp := v_resp || 'Último sinal: ' || coalesce(to_char(coalesce(a.ultima_corrida, (v_lugar->>'ultimo_sinal')::timestamptz) at time zone 'Europe/Lisbon', 'DD/MM HH24:MI'), 'nunca') || '.';
    return jsonb_build_object('sabe', true, 'resposta', v_resp);
  end if;

  -- O QUE FALHOU
  if q ~ '\m(falh|erro|errad|correu mal|chumb)\M' then
    v_resp := 'Falhas de ' || v_nome || ' nos últimos 7 dias:';
    v_n := 0;
    for r in
      select 'tarefa #' || d.id || ' ' || coalesce(d.titulo, '') || ': ' || coalesce(left(d.resultado, 160), 'sem resultado') as t, coalesce(d.terminada_em, d.created_at) as q
        from public.despacho d where d.para = p_agente and (d.estado = 'falhou' or d.auditada = false) and d.created_at > now() - interval '7 days'
      union all
      select 'corrida: ' || coalesce(left(c.erro, 160), 'erro sem texto'), c.quando from public.agentes_corridas c where c.agente = p_agente and c.ok = false and c.quando > now() - interval '7 days'
      union all
      select 'caso #' || s.id || ' ' || s.titulo || ' (' || s.vezes || 'x)', s.ultima_vez from public.sentinela_casos s where s.chefe = p_agente and s.estado not in ('fechado', 'ignorado')
      order by 2 desc limit 8
    loop
      v_n := v_n + 1;
      v_resp := v_resp || E'\n• ' || to_char(r.q at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') || ' — ' || r.t;
    end loop;
    if v_n = 0 then v_resp := v_nome || ' não tem falhas registadas nos últimos 7 dias.'; end if;
    return jsonb_build_object('sabe', true, 'resposta', v_resp);
  end if;

  -- QUANTO CUSTOU
  if q ~ '\m(quanto|cust|gast|dolar|euro)\M' then
    select coalesce(sum(custo_eur), 0) as total, count(*) as n into r from public.agentes_corridas where agente = p_agente and quando > now() - interval '7 days';
    v_resp := v_nome || ' custou ' || replace(round(r.total::numeric, 2)::text, '.', ',') || ' € em ' || r.n || ' corrida(s) nos últimos 7 dias';
    select coalesce(sum(custo_usd), 0) as total, count(*) as n into r from public.ia_gastos where robo = coalesce(a.sinal_chave, a.agente) and quando > now() - interval '7 days';
    if r.n > 0 then v_resp := v_resp || ' e ' || round(r.total::numeric, 2) || ' $ de IA em ' || r.n || ' pedido(s)'; end if;
    v_resp := v_resp || '. Teto por dia: ' || coalesce(replace(a.teto_dia_eur::text, '.', ','), 'sem teto') || ' €.';
    return jsonb_build_object('sabe', true, 'resposta', v_resp);
  end if;

  -- QUEM ÉS / O QUE FAZES (antes de "o que fizeste": "o que fazes" também bate lá)
  if q ~ '\m(quem es|quem é|o que fazes|o que faz|qual e o teu|teu papel|cargo)\M' then
    return jsonb_build_object('sabe', true, 'resposta', v_nome || ': ' || coalesce(a.papel, 'sem descrição') || '. Chefe: ' || coalesce(a.chefe, 'claude-ai') || '. Onde corro: ' || coalesce(a.computador, 'servidor') || '.');
  end if;

  -- O QUE FIZESTE: últimas corridas e tarefas (depois de falhou/custo: "últimos 7 dias" também diz "últimos")
  if q ~ '\m(o que (fizeste|fez|andaste|andou|fazes)|ultim[ao]s?|hoje|ontem|trabalhaste|resumo)\M' then
    v_resp := 'Últimos trabalhos de ' || v_nome || ':';
    v_n := 0;
    for r in
      select d.id, d.titulo, d.estado, left(d.resultado, 160) as resultado, coalesce(d.terminada_em, d.iniciada_em, d.created_at) as quando
        from public.despacho d where d.para = p_agente order by coalesce(d.terminada_em, d.iniciada_em, d.created_at) desc limit 5
    loop
      v_n := v_n + 1;
      v_resp := v_resp || E'\n• ' || to_char(r.quando at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') || ' — #' || r.id || ' ' || coalesce(r.titulo, '') || ' (' || coalesce(r.estado, '?') || ')' || coalesce(': ' || r.resultado, '');
    end loop;
    for r in
      select c.quando, c.ok, left(coalesce(c.resultado, c.erro, c.pedido), 120) as texto from public.agentes_corridas c where c.agente = p_agente order by c.quando desc limit 3
    loop
      v_n := v_n + 1;
      v_resp := v_resp || E'\n• corrida ' || to_char(r.quando at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') || ' ' || case when r.ok is null then '(a correr)' when r.ok then '(ok)' else '(falhou)' end || coalesce(': ' || r.texto, '');
    end loop;
    if v_n = 0 then
      v_resp := v_nome || ' não tem trabalhos registados' || case when a.fonte_sinal = 'corridas' then '.' else ' no despacho: é um robô automático, o sinal dele é ' || coalesce(a.fonte_sinal, '?') || '. Último sinal: ' || coalesce(v_lugar->>'ultimo_sinal', 'nenhum') || '.' end;
    end if;
    return jsonb_build_object('sabe', true, 'resposta', v_resp);
  end if;

  return jsonb_build_object('sabe', false, 'resposta', 'Não sei responder a isso pelo meu registo. Posso dizer o que fiz, porque estou parado, o que falhou e quanto custei; ou dá-me uma ordem (faz, trata, corrige).');
end $$;
revoke all on function public.admin_robo_perguntar(text,text) from public, anon;
grant execute on function public.admin_robo_perguntar(text,text) to authenticated;
comment on function public.admin_robo_perguntar(text,text) is 'Falar com o robô no painel (vigias-painel-2026-12-23 B4): responde pelo registo, cria tarefa se for ordem, abre ecrãs; sabe=false quando não sabe.';

-- PRONTO QUANDO: 10 perguntas de teste com a resposta esperada (test/robo_conversa_test.dart no Flutter e a prova em
-- rollback desta função com as mesmas 10 perguntas).
