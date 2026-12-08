-- Missão whatsapp-bora-sabe-tudo-2026-12-08 (pedido do Danilo 08/12 10:28: "o robô do WhatsApp da loja tem de
-- saber de tudo"). Caso real: a Rita (contacto das 2 farmácias parceiras) escreveu "Hoje ambas as farmácias estão
-- fechadas" e o robô respondeu "Entregamos de farmácia na Guarda." sem reconhecer a parceira.
--
-- 1. loja_contactos: quem fala por cada loja no WhatsApp (o telefone da loja não chega: a Rita não é nenhum deles).
-- 2. whatsapp_acoes_robo: o que o robô fez numa loja (fechar o dia, pausar, produto indisponível) com o estado
--    anterior, para o painel mostrar e DESFAZER.
-- 3. wa_quem_fala(tel): cliente / estafeta / parceiro (com as lojas) / dono_teste / desconhecido. Só service_role.
-- 4. wa_estado_lojas(ids): aberta agora? (horário + pausa). Só service_role.
-- 5. wa_robo_acao_loja(...): só um contacto REGISTADO dessa loja, com pode_operar, faz a loja fechar o dia, pausar,
--    reabrir ou marcar um produto indisponível; regista e avisa o dono (push do painel + Telegram). Em teste só
--    mexe em lojas de demonstração. Só service_role.
-- 6. admin_wa_desfazer_acao(id), admin_wa_reenviar_aviso(id), admin_wa_quem(numeros): ecrã WhatsApp do painel.
-- Só mexe em restaurants.pausa_ate e products.is_available (como o painel do parceiro). Nada de dinheiro.

-- 1 ------------------------------------------------------------------------------------------------------------
create table if not exists public.loja_contactos (
  id            bigint generated always as identity primary key,
  restaurant_id text not null references public.restaurants(id) on delete cascade,
  telefone      text not null,
  nome          text,
  papel         text not null default 'responsavel' check (papel in ('dono','responsavel','funcionario')),
  pode_operar   boolean not null default true,
  ativo         boolean not null default true,
  origem        text not null default 'manual',
  notas         text,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
create unique index if not exists loja_contactos_loja_tel on public.loja_contactos (restaurant_id, public.voz_tel9(telefone));
create index if not exists loja_contactos_tel9 on public.loja_contactos (public.voz_tel9(telefone)) where ativo;
alter table public.loja_contactos enable row level security;
create policy loja_contactos_admin on public.loja_contactos for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
grant select, insert, update, delete on public.loja_contactos to authenticated;
comment on table public.loja_contactos is 'Quem fala por cada loja no WhatsApp da Bora. pode_operar = o robô aceita deste número fechar o dia, pausar ou tirar produtos.';

-- 2 ------------------------------------------------------------------------------------------------------------
create table if not exists public.whatsapp_acoes_robo (
  id            bigint generated always as identity primary key,
  criado_em     timestamptz not null default now(),
  numero        text not null,
  restaurant_id text references public.restaurants(id) on delete set null,
  loja_nome     text,
  acao          text not null check (acao in ('fechar_hoje','pausar','reabrir','produto_indisponivel')),
  produto_id    text,
  produto_nome  text,
  antes         jsonb not null default '{}'::jsonb,
  depois        jsonb not null default '{}'::jsonb,
  mensagem      text,
  teste         boolean not null default false,
  desfeita_em   timestamptz,
  desfeita_por  uuid
);
create index if not exists whatsapp_acoes_robo_numero on public.whatsapp_acoes_robo (numero, criado_em desc);
alter table public.whatsapp_acoes_robo enable row level security;
create policy whatsapp_acoes_robo_admin on public.whatsapp_acoes_robo for select to authenticated using (public.is_admin());
grant select on public.whatsapp_acoes_robo to authenticated;

-- 3 ------------------------------------------------------------------------------------------------------------
create or replace function public.wa_quem_fala(p_tel text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v9 text := public.voz_tel9(p_tel);
  v_base jsonb;
  v_lojas jsonb;
begin
  if length(v9) < 9 then return jsonb_build_object('papel', 'desconhecido'); end if;
  -- Telemóvel de teste do dono (02/09): trata-se como o dono, sem nunca dizer o nome.
  if v9 = '931992662' then
    v_base := jsonb_build_object('papel', 'dono_teste',
      'nota', 'Número de teste de quem gere a Bora. Responde como a qualquer pessoa, sem dizer nomes nem que é o dono.');
  else
    v_base := public.voz_identificar(p_tel);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'loja_id', r.id, 'loja', r.name, 'tipo', r.category, 'parceira', coalesce(r.is_partner, false),
           'nome_contacto', c.nome, 'pode_operar', c.pode_operar) order by r.name), '[]'::jsonb)
    into v_lojas
    from public.loja_contactos c join public.restaurants r on r.id = c.restaurant_id
   where c.ativo and public.voz_tel9(c.telefone) = v9;
  if jsonb_array_length(v_lojas) > 0 then
    if v_base->>'papel' in ('desconhecido', 'cliente') then
      v_base := v_base || jsonb_build_object('papel', 'parceiro');
    end if;
    if (v_base->>'nome') is null and (v_lojas->0->>'nome_contacto') is not null then
      v_base := v_base || jsonb_build_object('nome', v_lojas->0->>'nome_contacto');
    end if;
    v_base := v_base || jsonb_build_object('lojas_que_representa', v_lojas);
  end if;
  return v_base;
end $$;
revoke all on function public.wa_quem_fala(text) from public, anon, authenticated;
grant execute on function public.wa_quem_fala(text) to service_role;

-- 4 ------------------------------------------------------------------------------------------------------------
create or replace function public.wa_estado_lojas(p_ids text[])
returns jsonb language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'loja_id', r.id, 'loja', r.name,
    'disponivel_na_app', r.approval_status = 'approved' and not coalesce(r.coming_soon, false),
    'em_pausa_ate', case when r.pausa_ate > now() then to_char(r.pausa_ate at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') end,
    'aberta_agora', coalesce((o.e->>'is_open')::boolean, true) and not coalesce(r.pausa_ate > now(), false)
                    and r.approval_status = 'approved' and not coalesce(r.coming_soon, false),
    'fecha_daqui_a_min', o.e->'closes_in_minutes',
    'abre_as', o.e->'opens_at',
    'horario', r.business_hours) order by r.name), '[]'::jsonb)
  from public.restaurants r
  cross join lateral (select public.is_partner_open(r.id, now()) as e) o
  where r.id = any(p_ids)
$$;
revoke all on function public.wa_estado_lojas(text[]) from public, anon, authenticated;
grant execute on function public.wa_estado_lojas(text[]) to service_role;

-- 5 ------------------------------------------------------------------------------------------------------------
create or replace function public.wa_robo_acao_loja(
  p_tel text, p_restaurant_id text, p_acao text, p_produto text default null, p_minutos int default null,
  p_mensagem text default null, p_teste boolean default false)
returns jsonb language plpgsql security definer set search_path to 'public', 'extensions' as $$
declare
  v9 text := public.voz_tel9(p_tel);
  r public.restaurants%rowtype;
  c public.loja_contactos%rowtype;
  v_ate timestamptz;
  v_antes jsonb; v_depois jsonb;
  v_prod record; v_n int; v_prod_id text; v_prod_nome text;
  v_id bigint;
  v_txt text;
  v_q text;
begin
  if p_acao not in ('fechar_hoje','pausar','reabrir','produto_indisponivel') then
    return jsonb_build_object('ok', false, 'erro', 'acao_desconhecida');
  end if;
  select * into r from public.restaurants where id = p_restaurant_id;
  if not found then return jsonb_build_object('ok', false, 'erro', 'loja_nao_existe'); end if;
  -- Só um contacto registado desta loja, ativo e com pode_operar. Número desconhecido nunca mexe em loja nenhuma.
  select * into c from public.loja_contactos
   where restaurant_id = p_restaurant_id and ativo and public.voz_tel9(telefone) = v9 limit 1;
  if not found or length(v9) < 9 then
    return jsonb_build_object('ok', false, 'erro', 'nao_e_contacto_registado_desta_loja');
  end if;
  if not c.pode_operar then
    return jsonb_build_object('ok', false, 'erro', 'contacto_sem_permissao_para_mexer_na_loja');
  end if;
  -- Testes só em lojas de demonstração; lojas de demonstração só em teste.
  if coalesce(p_teste, false) <> (r.name ~* '(teste|demo)') then
    return jsonb_build_object('ok', false, 'erro', case when p_teste then 'teste_so_em_loja_de_demonstracao' else 'loja_de_demonstracao_so_em_teste' end);
  end if;

  if p_acao in ('fechar_hoje', 'pausar', 'reabrir') then
    v_antes := jsonb_build_object('pausa_ate', r.pausa_ate);
    if p_acao = 'fechar_hoje' then
      -- Igual a partner_pausar_loja: até ao fim do dia de Lisboa.
      v_ate := (date_trunc('day', now() at time zone 'Europe/Lisbon') + interval '1 day') at time zone 'Europe/Lisbon';
    elsif p_acao = 'pausar' then
      if p_minutos is null or p_minutos < 10 or p_minutos > 480 then
        return jsonb_build_object('ok', false, 'erro', 'minutos_entre_10_e_480');
      end if;
      v_ate := now() + make_interval(mins => p_minutos);
    else
      v_ate := null;
    end if;
    update public.restaurants set pausa_ate = v_ate where id = r.id;
    v_depois := jsonb_build_object('pausa_ate', v_ate);
  else
    v_q := lower(extensions.unaccent(btrim(coalesce(p_produto, ''))));
    if length(v_q) < 3 then return jsonb_build_object('ok', false, 'erro', 'diz_o_nome_do_produto'); end if;
    select count(*) into v_n from public.products p
     where p.restaurant_id = r.id and coalesce(p.is_available, true)
       and lower(extensions.unaccent(p.name)) like '%' || v_q || '%';
    if v_n = 0 then
      return jsonb_build_object('ok', false, 'erro', 'produto_nao_encontrado',
        'parecidos', (select coalesce(jsonb_agg(x.name), '[]'::jsonb) from (
           select p.name from public.products p where p.restaurant_id = r.id
            order by extensions.similarity(lower(extensions.unaccent(p.name)), v_q) desc limit 5) x));
    elsif v_n > 1 then
      return jsonb_build_object('ok', false, 'erro', 'varios_produtos_confirma_qual',
        'candidatos', (select jsonb_agg(x.name) from (
           select p.name from public.products p where p.restaurant_id = r.id and coalesce(p.is_available, true)
              and lower(extensions.unaccent(p.name)) like '%' || v_q || '%' order by p.name limit 8) x));
    end if;
    select p.id, p.name, p.is_available into v_prod from public.products p
     where p.restaurant_id = r.id and coalesce(p.is_available, true)
       and lower(extensions.unaccent(p.name)) like '%' || v_q || '%' limit 1;
    v_prod_id := v_prod.id; v_prod_nome := v_prod.name;
    update public.products set is_available = false where id = v_prod_id;
    v_antes := jsonb_build_object('is_available', coalesce(v_prod.is_available, true));
    v_depois := jsonb_build_object('is_available', false);
  end if;

  insert into public.whatsapp_acoes_robo (numero, restaurant_id, loja_nome, acao, produto_id, produto_nome, antes, depois, mensagem, teste)
  values (v9, r.id, r.name, p_acao, v_prod_id, v_prod_nome, v_antes, v_depois, left(p_mensagem, 1000), coalesce(p_teste, false))
  returning id into v_id;

  v_txt := (case when p_teste then '[TESTE] ' else '' end) || '💬 WhatsApp: ' ||
    case p_acao
      when 'fechar_hoje' then r.name || ' fechada até ao fim do dia'
      when 'pausar' then r.name || ' em pausa até ' || to_char(v_ate at time zone 'Europe/Lisbon', 'HH24:MI')
      when 'reabrir' then r.name || ' reaberta (pausa tirada)'
      else 'produto indisponível em ' || r.name || ': ' || v_prod_nome end
    || E'\n' || coalesce(c.nome, 'Contacto') || ' (' || v9 || ') escreveu: "' || left(coalesce(p_mensagem, ''), 200)
    || '". Toca para ver e, se estiver errado, Desfazer.';
  begin
    perform public.notify_admin_urgent_push('whatsapp_robo_acao', v_txt, 'restaurant', r.id,
      jsonb_build_object('acao_id', v_id, 'push_ref', 'wa-acao-' || v_id), '/admin/whatsapp');
  exception when others then
    raise notice 'wa_robo_acao_loja aviso falhou: %', sqlerrm;
  end;

  return jsonb_build_object('ok', true, 'acao_id', v_id, 'loja', r.name, 'acao', p_acao,
    'volta_as', case when v_ate is not null then to_char(v_ate at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') end,
    'produto', v_prod_nome, 'dono_avisado', true);
end $$;
revoke all on function public.wa_robo_acao_loja(text, text, text, text, int, text, boolean) from public, anon, authenticated;
grant execute on function public.wa_robo_acao_loja(text, text, text, text, int, text, boolean) to service_role;

-- 6 ------------------------------------------------------------------------------------------------------------
create or replace function public.admin_wa_desfazer_acao(p_id bigint)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare a public.whatsapp_acoes_robo%rowtype;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  select * into a from public.whatsapp_acoes_robo where id = p_id for update;
  if not found then return jsonb_build_object('ok', false, 'erro', 'nao_existe'); end if;
  if a.desfeita_em is not null then return jsonb_build_object('ok', true, 'ja_desfeita', true); end if;
  if a.acao in ('fechar_hoje', 'pausar', 'reabrir') then
    update public.restaurants set pausa_ate = nullif(a.antes->>'pausa_ate', '')::timestamptz where id = a.restaurant_id;
  elsif a.acao = 'produto_indisponivel' and a.produto_id is not null then
    update public.products set is_available = coalesce((a.antes->>'is_available')::boolean, true) where id = a.produto_id;
  end if;
  update public.whatsapp_acoes_robo set desfeita_em = now(), desfeita_por = auth.uid() where id = p_id;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.admin_wa_desfazer_acao(bigint) from public, anon;
grant execute on function public.admin_wa_desfazer_acao(bigint) to authenticated;

-- Reenviar um aviso que não saiu (enviada=false): volta à fila partilhada da porta que está a servir.
create or replace function public.admin_wa_reenviar_aviso(p_id bigint)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare m public.whatsapp_messages%rowtype; v_porta text; v_num text;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  select * into m from public.whatsapp_messages where id = p_id;
  if not found or m.direcao <> 'saida' then return jsonb_build_object('ok', false, 'erro', 'nao_e_mensagem_de_saida'); end if;
  if coalesce(m.enviada, false) then return jsonb_build_object('ok', false, 'erro', 'ja_foi_enviada'); end if;
  v_porta := case when coalesce((select value::text from public.whatsapp_settings where key = 'vps_emparelhada'), 'false') = 'true'
                  then 'vps-baileys' else 'pc-extensao' end;
  v_num := regexp_replace(m.numero, '\D', '', 'g');
  if length(v_num) = 9 then v_num := '351' || v_num; end if;
  insert into public.whatsapp_saida (numero, texto, porta_destino, motivo, origem, estado)
  values (v_num, m.texto, v_porta, 'reenviar-painel', m.id::text, 'pendente');
  update public.whatsapp_messages set entrega_estado = 'reenviada', entrega_erro = 'reenviada pelo painel' where id = p_id;
  return jsonb_build_object('ok', true, 'porta', v_porta);
end $$;
revoke all on function public.admin_wa_reenviar_aviso(bigint) from public, anon;
grant execute on function public.admin_wa_reenviar_aviso(bigint) to authenticated;

-- Quem é cada número da lista de conversas (tipo de contacto e lojas).
create or replace function public.admin_wa_quem(p_numeros text[])
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare v jsonb := '{}'::jsonb; n text;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  foreach n in array coalesce(p_numeros, '{}'::text[]) loop
    v := v || jsonb_build_object(n, public.wa_quem_fala(n));
  end loop;
  return v;
end $$;
revoke all on function public.admin_wa_quem(text[]) from public, anon;
grant execute on function public.admin_wa_quem(text[]) to authenticated;

-- Seed: contactos que já existem ---------------------------------------------------------------------------------
-- Rita: contacto das 2 farmácias parceiras (whatsapp_messages 2202, 08/12).
insert into public.loja_contactos (restaurant_id, telefone, nome, papel, origem, notas)
select id, '351966272229', 'Rita', 'responsavel', 'whatsapp-2026-12-08', 'Avisa os fechos das duas farmácias.'
  from public.restaurants where id in ('farmacia-se-guarda', 'farmacia-teixeira-guarda')
on conflict do nothing;
-- Telemóvel de alertas e telefone das lojas parceiras aprovadas.
insert into public.loja_contactos (restaurant_id, telefone, papel, origem)
select r.id, r.alert_call_phone, 'responsavel', 'restaurants.alert_call_phone'
  from public.restaurants r
 where r.is_partner and r.approval_status = 'approved' and length(public.voz_tel9(r.alert_call_phone)) = 9
on conflict do nothing;
insert into public.loja_contactos (restaurant_id, telefone, papel, origem)
select r.id, r.phone, 'responsavel', 'restaurants.phone'
  from public.restaurants r
 where r.is_partner and r.approval_status = 'approved' and length(public.voz_tel9(r.phone)) = 9
   and r.name !~* '(teste|demo)'
on conflict do nothing;
-- Dono da conta de parceiro (users.phone de restaurants.user_id).
insert into public.loja_contactos (restaurant_id, telefone, nome, papel, origem)
select r.id, u.phone, nullif(split_part(coalesce(u.name, ''), ' ', 1), ''), 'dono', 'conta de parceiro'
  from public.restaurants r join public.users u on u.id = r.user_id
 where r.is_partner and r.approval_status = 'approved' and length(public.voz_tel9(u.phone)) = 9
   and r.name !~* '(teste|demo)'
on conflict do nothing;
-- Dono dos robôs das lojas (assistant_tenants.owner_number com loja).
insert into public.loja_contactos (restaurant_id, telefone, papel, origem)
select t.restaurant_id, t.owner_number, 'dono', 'assistant_tenants.owner_number'
  from public.assistant_tenants t
 where t.restaurant_id is not null and length(public.voz_tel9(t.owner_number)) = 9
   and exists (select 1 from public.restaurants r where r.id = t.restaurant_id)
on conflict do nothing;
-- Contacto de PROVA da loja de demonstração (número que não existe no WhatsApp: nunca recebe nada).
insert into public.loja_contactos (restaurant_id, telefone, nome, papel, origem, notas)
select 'demo-parceiro-loja', '351900000001', 'Contacto de teste', 'responsavel', 'provas',
       'Só para as provas do robô do WhatsApp (missão 08/12). Número que não existe.'
 where exists (select 1 from public.restaurants where id = 'demo-parceiro-loja')
on conflict do nothing;
