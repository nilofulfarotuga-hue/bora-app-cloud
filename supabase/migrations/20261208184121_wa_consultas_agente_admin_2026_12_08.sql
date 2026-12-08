-- Missão robos-sabem-tudo-2026-12-08, adendo 1 (escada c): paridade do painel admin para a fila
-- wa_consultas_agente (regra da casa: toda a feature nova tem ecrã no painel: ver, responder, ligar/desligar).
--
-- Interruptor whatsapp_settings.wa_consultar_agente_ligado (nasce DESLIGADO): enquanto o trabalhador do PC
-- (agente_consultas.py) não estiver instalado, o robô não promete "vou confirmar" e segue para a equipa como antes.
-- Liga-se no ecrã "Perguntas ao agente (WhatsApp)" depois da prova do passo 7 do AGENTE-CONSULTAS-INSTALAR.md.
--
--   admin_wa_consultas_agente(p_estado)            — lista (só admin), as abertas primeiro
--   admin_wa_consulta_responder(p_id, p_resposta)  — a equipa responde ela própria (sai pela whatsapp_saida; auditado)
--   admin_wa_consulta_devolver(p_id)               — tira a conversa ao agente e devolve-a ao robô (auditado)
--   admin_wa_consultar_agente_ligar(p_ligado)      — interruptor (auditado)

insert into public.whatsapp_settings (key, value, updated_at)
values ('wa_consultar_agente_ligado', 'false'::jsonb, now())
on conflict (key) do nothing;

create or replace function public.admin_wa_consultas_agente(p_estado text default null)
returns setof public.wa_consultas_agente
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  return query
  select * from public.wa_consultas_agente c
   where p_estado is null or p_estado = '' or c.estado = p_estado
   order by case when c.estado in ('pendente', 'a_tratar') then 0 when c.estado = 'expirada' then 1 else 2 end,
            c.criado_em desc
   limit 300;
end $function$;

create or replace function public.admin_wa_consulta_responder(p_id uuid, p_resposta text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v public.wa_consultas_agente;
  v_txt text := left(btrim(coalesce(p_resposta, '')), 1500);
  v_saida uuid;
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  if length(v_txt) < 2 then raise exception 'a resposta está vazia'; end if;
  select * into v from public.wa_consultas_agente where id = p_id for update;
  if v.id is null then raise exception 'pergunta não existe'; end if;
  if v.estado in ('respondida', 'enviada') then raise exception 'esta pergunta já foi respondida'; end if;
  if v.canal = 'whatsapp' and not v.teste and coalesce(v.numero, '') <> '' then
    insert into public.whatsapp_saida (numero, texto, porta_destino, motivo, origem)
    values (v.numero, v_txt, public._wa_consulta_porta(v.numero), 'consultar_agente:equipa', v.id::text)
    returning id into v_saida;
  end if;
  update public.wa_consultas_agente
     set estado = case when v_saida is not null then 'enviada' else 'respondida' end,
         resposta = v_txt, respondido_em = now(), saida_id = v_saida,
         pego_por = 'admin:' || coalesce(auth.uid()::text, '?'),
         nota = concat_ws(' · ', nota, 'respondida pela equipa no painel')
   where id = v.id;
  perform public.log_admin_action('wa_consulta_responder'::text, 'wa_consultas_agente'::text, p_id::text,
    jsonb_build_object('estado_antes', v.estado, 'resposta', v_txt, 'teste', v.teste));
  return jsonb_build_object('ok', true, 'mensagem_na_fila', v_saida is not null);
end $function$;

create or replace function public.admin_wa_consulta_devolver(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_conversa text;
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  select conversa into v_conversa from public.wa_consultas_agente where id = p_id;
  if v_conversa is null then raise exception 'pergunta não existe ou sem conversa'; end if;
  update public.wa_consultas_agente set assumir_ate = null
   where conversa = v_conversa and assumir_ate > now();
  perform public.log_admin_action('wa_consulta_devolver'::text, 'wa_consultas_agente'::text, p_id::text,
    jsonb_build_object('conversa', v_conversa));
  return jsonb_build_object('ok', true);
end $function$;

create or replace function public.admin_wa_consultar_agente_ligar(p_ligado boolean)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  insert into public.whatsapp_settings (key, value, updated_at)
  values ('wa_consultar_agente_ligado', to_jsonb(coalesce(p_ligado, false)), now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  perform public.log_admin_action('wa_consultar_agente_ligar'::text, 'whatsapp_settings'::text,
    'wa_consultar_agente_ligado'::text, jsonb_build_object('ligado', p_ligado));
  return jsonb_build_object('ok', true, 'ligado', coalesce(p_ligado, false));
end $function$;

grant execute on function public.admin_wa_consultas_agente(text) to authenticated;
grant execute on function public.admin_wa_consulta_responder(uuid, text) to authenticated;
grant execute on function public.admin_wa_consulta_devolver(uuid) to authenticated;
grant execute on function public.admin_wa_consultar_agente_ligar(boolean) to authenticated;
