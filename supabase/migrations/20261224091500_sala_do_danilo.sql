-- Sala do Danilo (24/12/2026, sim do Danilo às 08:59): o que espera por ele, num sítio só, e a resposta dele.
-- Dinheiro: esta função NUNCA autoriza valores. O sim a uma autorização continua só no painel (/admin/autorizacoes).
create or replace view public.espera_danilo with (security_invoker = true) as
select 'pergunta'::text f, id i, case when respondida_por like '%assistente%' then 'assist' else pedida_por end q,
       coalesce(danilo_pedido, pergunta) p, contexto c, null::text s, coalesce(respondida_em, criada_em) d, urgencia in ('hoje','agora') ug
  from public.hermes_perguntas where estado = 'no-danilo'
union all select 'autorizacao', id, pedida_por, acao || coalesce(' (' || replace(valor_eur::text, '.', ',') || ' €)', ''), porque, null, criada_em, true
  from public.hermes_autorizacoes where estado = 'pendente' and not coalesce(teste, false) and expira_em > now()
union all select 'licenca', id, pedida_por, o_que, porque, null, criada_em, false from public.licencas where estado = 'pendente'
union all select 'tarefa', id, para, titulo, null, left(resultado, 300), atualizada_em, false
  from public.despacho where estado = 'a-espera-do-danilo' and atualizada_em > now() - interval '7 days'
union all select 'caixa', id, 'claude-ai', titulo, left(conteudo, 240), null, criado_em, false
  from public.caixa_guardados where estado = 'precisa-danilo' and criado_em > now() - interval '14 days'
union all select 'caso', id, chefe, titulo, causa, null, atualizado_em, prioridade = 'P0'
  from public.sentinela_casos where espera_danilo and estado not in ('fechado','ignorado');
revoke all on public.espera_danilo from public, anon, authenticated;

create or replace function public.admin_espera_danilo() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not coalesce(public.is_admin(), false) then raise exception 'só o Danilo' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(to_jsonb(e) order by e.ug desc, e.d) from public.espera_danilo e), '[]'::jsonb);
end $$;
revoke all on function public.admin_espera_danilo() from public, anon;
grant execute on function public.admin_espera_danilo() to authenticated;

create or replace function public.danilo_responder(p_fonte text, p_id bigint, p_decisao text, p_resposta text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_txt text := nullif(btrim(left(coalesce(p_resposta, ''), 1000)), ''); v_msg text; r jsonb; v_para text; v_desp bigint; n int := 0;
begin
  -- Os robôs entram com chave de serviço (há claims e não são admin): não podem responder em nome dele.
  if nullif(current_setting('request.jwt.claims', true), '') is not null and not coalesce(public.is_admin(), false) then
    raise exception 'só o Danilo responde aqui' using errcode = '42501';
  end if;
  if p_decisao is null or p_decisao not in ('sim','nao','texto') or (p_decisao = 'texto' and v_txt is null) then
    return jsonb_build_object('ok', false, 'erro', 'escolhe Sim, Não ou escreve a resposta');
  end if;
  v_msg := 'O Danilo respondeu: ' || case p_decisao when 'sim' then 'Sim.' when 'nao' then 'Não.' else '' end || coalesce(' ' || v_txt, '');

  if p_fonte = 'pergunta' then
    if not exists (select 1 from hermes_perguntas where id = p_id and estado = 'no-danilo') then
      return jsonb_build_object('ok', false, 'erro', 'este pedido já não está à tua espera');
    end if;
    r := public.admin_hermes_pergunta_responder(p_id, case p_decisao when 'sim' then 'faz' when 'nao' then 'nao-facas' else 'faz-assim' end,
           v_msg, null, null, v_msg, 'danilo-predio');
    if not coalesce((r->>'ok')::boolean, false) then return r; end if;
    n := 1; v_desp := (r->>'aviso_despacho')::bigint;
  elsif p_fonte = 'autorizacao' then
    if p_decisao <> 'nao' then
      return jsonb_build_object('ok', false, 'erro', 'o sim a dinheiro dá-se só no painel, em Autorizações');
    end if;
    r := public.hermes_autorizacao_decidir(p_id, 'recusada', 'painel', 'danilo-predio', v_msg, null);
    if not coalesce((r->>'ok')::boolean, false) then return r; end if;
    n := 1;
  elsif p_fonte = 'licenca' then
    if p_decisao = 'texto' then return jsonb_build_object('ok', false, 'erro', 'aqui é Sim ou Não'); end if;
    update licencas set estado = case p_decisao when 'sim' then 'permitida' else 'negada' end, respondida_em = now(), resposta_nota = v_msg
     where id = p_id and estado = 'pendente';
    get diagnostics n = row_count;
  elsif p_fonte = 'tarefa' then
    update despacho set estado = 'aberta', iniciada_em = null, terminada_em = null, tarefa = tarefa || E'\n\n' || v_msg ||
           E'\nSegue por esta resposta. Se mexer em dinheiro, pede a autorização pela porta: esta resposta não a substitui.'
     where id = p_id and estado = 'a-espera-do-danilo';
    get diagnostics n = row_count; v_desp := p_id;
  elsif p_fonte = 'caixa' then
    update caixa_guardados set estado = case p_decisao when 'nao' then 'rejeitado' when 'sim' then 'aprovado' else 'analisado' end,
           decisao = v_msg, analisado_em = now()
     where id = p_id and estado = 'precisa-danilo';
    get diagnostics n = row_count;
  elsif p_fonte = 'caso' then
    update sentinela_casos set espera_danilo = false, atualizado_em = now(),
           estado = case when p_decisao = 'nao' then 'ignorado' else 'a-consertar' end,
           motivo_ignorado = case when p_decisao = 'nao' then v_msg else motivo_ignorado end,
           fechado_em = case when p_decisao = 'nao' then now() end, fechado_por = case when p_decisao = 'nao' then 'danilo' end
     where id = p_id and espera_danilo and estado not in ('fechado','ignorado') returning coalesce(chefe, 'emerson') into v_para;
    get diagnostics n = row_count;
    if n = 1 and p_decisao = 'nao' then
      update sentinela_eventos set tratado_em = now(), tratado_por = 'ignorado' where caso_id = p_id and tratado_em is null;
    elsif n = 1 then
      insert into despacho (origem, para, tipo, prioridade, titulo, tarefa)
      select 'evento', v_para, 'tarefa', 90, '[caso ' || id || ' ' || prioridade || '] ' || left(titulo, 120),
             v_msg || E'\nCaso ' || id || ' (' || area || '). Escreve a causa, o conserto e a prova. Dinheiro só com autorização pela porta. Dados: ' || dados::text
        from sentinela_casos where id = p_id returning id into v_desp;
      update sentinela_casos set despacho_id = v_desp where id = p_id;
    end if;
  else
    return jsonb_build_object('ok', false, 'erro', 'tipo de pedido desconhecido');
  end if;
  if n = 0 then return jsonb_build_object('ok', false, 'erro', 'este pedido já não está à tua espera'); end if;
  insert into admin_audit_log (admin_email, action, entity_type, entity_id_text, details)
  values ('danilo@predio', 'danilo_responder', p_fonte, p_id::text, jsonb_build_object('decisao', p_decisao, 'resposta', v_txt, 'despacho_id', v_desp));
  return jsonb_build_object('ok', true, 'fonte', p_fonte, 'id', p_id, 'despacho_id', v_desp);
end $$;
revoke all on function public.danilo_responder(text, bigint, text, text) from public, anon;
grant execute on function public.danilo_responder(text, bigint, text, text) to authenticated;
