-- Missão whatsapp-bora-sabe-tudo-2026-12-08, ADENDO 1 do Danilo (10:55): o robô do WhatsApp trata do que o cliente
-- pede, com confirmação, e sabe se fala com cliente, parceiro, amigo ou com o dono.
--
-- 1. whatsapp_settings.robo_acoes: interruptor por tipo de ação (o painel liga/desliga).
-- 2. whatsapp_pedidos_cliente: o que o cliente pediu pelo WhatsApp sobre um pedido DELE (mudar morada, hora, nota,
--    telefone, cancelar), já confirmado com ele. Morada/hora/nota de um pedido não têm função do cliente na app e
--    mexem na taxa de entrega: ficam para a equipa fazer no painel, com aviso urgente (push + Telegram).
-- 3. wa_cliente_pedido(...): só sobre pedidos do próprio número; o cancelamento entra pela mesma fila da app
--    (cancellation_requests, que o painel aprova com a regra da taxa). Só service_role.
-- 4. wa_quem_fala: + 'dono' (351931992662) e 'amigo' (contacto guardado no WhatsApp com nome, sem conta Bora, ou
--    marcado pessoal no painel).
-- 5. admin_wa_pedido_cliente_estado / admin_wa_robo_acoes_definir: painel.

-- 1 ------------------------------------------------------------------------------------------------------------
insert into public.whatsapp_settings (key, value)
values ('robo_acoes', '{"fechar_loja": true, "produto_indisponivel": true, "cancelar": true, "mudar_morada": true, "mudar_hora": true, "nota": true}'::jsonb)
on conflict (key) do nothing;

create or replace function public._wa_acao_ligada(p_tipo text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce((select (value->>p_tipo)::boolean from public.whatsapp_settings where key = 'robo_acoes'), true)
$$;
revoke all on function public._wa_acao_ligada(text) from public, anon, authenticated;
grant execute on function public._wa_acao_ligada(text) to service_role;

create or replace function public.admin_wa_robo_acoes_definir(p_tipo text, p_ligado boolean)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v jsonb;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_tipo not in ('fechar_loja','produto_indisponivel','cancelar','mudar_morada','mudar_hora','nota') then
    return jsonb_build_object('ok', false, 'erro', 'tipo_desconhecido');
  end if;
  update public.whatsapp_settings
     set value = coalesce(value, '{}'::jsonb) || jsonb_build_object(p_tipo, p_ligado), updated_at = now()
   where key = 'robo_acoes'
  returning value into v;
  return jsonb_build_object('ok', true, 'robo_acoes', v);
end $$;
revoke all on function public.admin_wa_robo_acoes_definir(text, boolean) from public, anon;
grant execute on function public.admin_wa_robo_acoes_definir(text, boolean) to authenticated;

-- 2 ------------------------------------------------------------------------------------------------------------
create table if not exists public.whatsapp_pedidos_cliente (
  id          bigint generated always as identity primary key,
  criado_em   timestamptz not null default now(),
  numero      text not null,
  order_id    text,
  tipo        text not null check (tipo in ('mudar_morada','mudar_hora','nota','telefone','cancelar')),
  pedido      text not null,
  confirmado  boolean not null default false,
  estado      text not null default 'pendente' check (estado in ('pendente','feito','recusado')),
  cancel_req  text,
  teste       boolean not null default false,
  tratado_em  timestamptz,
  tratado_por uuid,
  nota_equipa text
);
create index if not exists whatsapp_pedidos_cliente_numero on public.whatsapp_pedidos_cliente (numero, criado_em desc);
alter table public.whatsapp_pedidos_cliente enable row level security;
create policy whatsapp_pedidos_cliente_admin on public.whatsapp_pedidos_cliente for select to authenticated using (public.is_admin());
grant select on public.whatsapp_pedidos_cliente to authenticated;

-- 3 ------------------------------------------------------------------------------------------------------------
create or replace function public.wa_cliente_pedido(
  p_tel text, p_order_id text, p_tipo text, p_pedido text, p_confirmado boolean, p_teste boolean default false)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v9 text := public.voz_tel9(p_tel);
  v_quem jsonb := public.voz_identificar(p_tel);
  o record;
  v_id bigint;
  v_req text;
  v_txt text;
  v_chave text := case p_tipo when 'cancelar' then 'cancelar' when 'mudar_morada' then 'mudar_morada'
                              when 'mudar_hora' then 'mudar_hora' else 'nota' end;
begin
  if p_tipo not in ('mudar_morada','mudar_hora','nota','telefone','cancelar') then
    return jsonb_build_object('ok', false, 'erro', 'tipo_desconhecido');
  end if;
  if not coalesce(p_confirmado, false) then
    return jsonb_build_object('ok', false, 'erro', 'repete_o_que_vai_ser_feito_e_pede_confirmacao_primeiro');
  end if;
  if not public._wa_acao_ligada(v_chave) then
    return jsonb_build_object('ok', false, 'erro', 'acao_desligada_no_painel_passa_a_equipa');
  end if;
  if length(v9) < 9 then return jsonb_build_object('ok', false, 'erro', 'numero_desconhecido'); end if;
  -- Só pedidos deste número (telefone do pedido ou conta com este telefone). Número sem pedidos não mexe em nada.
  select id, status, user_id, vendor_name, scheduled_for into o from public.orders
   where (id = p_order_id or (length(coalesce(p_order_id, '')) >= 8 and id like p_order_id || '%'))
     and created_at > now() - interval '14 days'
     and (public.voz_tel9(client_phone) = v9 or (v_quem->>'user_id' is not null and user_id::text = v_quem->>'user_id'))
   limit 1;
  if not found then return jsonb_build_object('ok', false, 'erro', 'pedido_nao_e_deste_numero'); end if;
  if o.status in ('delivered','cancelled','rejected') then
    return jsonb_build_object('ok', false, 'erro', 'pedido_ja_terminou', 'estado', o.status);
  end if;
  if p_tipo = 'mudar_morada' and o.status in ('pickedUp','onTheWay') then
    return jsonb_build_object('ok', false, 'erro', 'pedido_ja_recolhido_passa_a_equipa');
  end if;

  if p_tipo = 'cancelar' and not coalesce(p_teste, false) then
    if o.user_id is null then return jsonb_build_object('ok', false, 'erro', 'pedido_sem_conta_passa_a_equipa'); end if;
    begin
      insert into public.cancellation_requests (order_id, requester_role, requester_id, reason, status)
      values (o.id, 'client', o.user_id, 'Pedido pelo WhatsApp: ' || left(coalesce(p_pedido, ''), 300), 'pending')
      returning id::text into v_req;
    exception when unique_violation then
      return jsonb_build_object('ok', true, 'ja_havia_pedido_de_cancelamento', true);
    end;
  end if;

  insert into public.whatsapp_pedidos_cliente (numero, order_id, tipo, pedido, confirmado, cancel_req, teste)
  values (v9, o.id, p_tipo, left(coalesce(p_pedido, ''), 1000), true, v_req, coalesce(p_teste, false))
  returning id into v_id;

  v_txt := (case when p_teste then '[TESTE] ' else '' end) || '💬 WhatsApp — cliente pede: ' ||
    case p_tipo when 'mudar_morada' then 'mudar a MORADA' when 'mudar_hora' then 'mudar a HORA'
                when 'cancelar' then 'CANCELAR' when 'telefone' then 'mudar o telefone' else 'nota' end ||
    ' do pedido ' || left(o.id, 8) || ' (' || coalesce(o.vendor_name, '?') || ', ' || o.status || ')' ||
    E'\n' || left(coalesce(p_pedido, ''), 300) || E'\nConfirmado pelo cliente no WhatsApp. Trata no painel.';
  begin
    perform public.notify_admin_urgent_push('whatsapp_pedido_cliente', v_txt, 'order', o.id,
      jsonb_build_object('pedido_cliente_id', v_id, 'push_ref', 'wa-pedido-' || v_id), '/admin/whatsapp');
  exception when others then
    raise notice 'wa_cliente_pedido aviso falhou: %', sqlerrm;
  end;
  return jsonb_build_object('ok', true, 'id', v_id, 'pedido', left(o.id, 8), 'loja', o.vendor_name, 'estado_pedido', o.status,
    'cancelamento', case when p_tipo = 'cancelar' then 'pedido de cancelamento registado; a equipa aplica a regra da taxa' end,
    'equipa_avisada', true);
end $$;
revoke all on function public.wa_cliente_pedido(text, text, text, text, boolean, boolean) from public, anon, authenticated;
grant execute on function public.wa_cliente_pedido(text, text, text, text, boolean, boolean) to service_role;

create or replace function public.admin_wa_pedido_cliente_estado(p_id bigint, p_estado text, p_nota text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_estado not in ('pendente','feito','recusado') then return jsonb_build_object('ok', false, 'erro', 'estado'); end if;
  update public.whatsapp_pedidos_cliente
     set estado = p_estado, nota_equipa = coalesce(p_nota, nota_equipa),
         tratado_em = case when p_estado = 'pendente' then null else now() end, tratado_por = auth.uid()
   where id = p_id;
  return jsonb_build_object('ok', found);
end $$;
revoke all on function public.admin_wa_pedido_cliente_estado(bigint, text, text) from public, anon;
grant execute on function public.admin_wa_pedido_cliente_estado(bigint, text, text) to authenticated;

-- 4 ------------------------------------------------------------------------------------------------------------
create or replace function public.wa_quem_fala(p_tel text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v9 text := public.voz_tel9(p_tel);
  v_base jsonb;
  v_lojas jsonb;
  c record;
begin
  if length(v9) < 9 then return jsonb_build_object('papel', 'desconhecido'); end if;
  -- O dono (telemóvel pessoal, regra de 02/09). Responde como assistente dele; nunca diz o nome a terceiros.
  if v9 = '931992662' then
    return jsonb_build_object('papel', 'dono',
      'nota', 'É o dono da Bora a falar contigo, do telemóvel dele. Respondes como assistente dele: podes dar dados internos e fazer o que ele pedir, dentro do que as ferramentas deixam. Nunca escrevas o nome dele.');
  end if;
  v_base := public.voz_identificar(p_tel);
  select coalesce(jsonb_agg(jsonb_build_object(
           'loja_id', r.id, 'loja', r.name, 'tipo', r.category, 'parceira', coalesce(r.is_partner, false),
           'nome_contacto', lc.nome, 'pode_operar', lc.pode_operar) order by r.name), '[]'::jsonb)
    into v_lojas
    from public.loja_contactos lc join public.restaurants r on r.id = lc.restaurant_id
   where lc.ativo and public.voz_tel9(lc.telefone) = v9;
  if jsonb_array_length(v_lojas) > 0 then
    if v_base->>'papel' in ('desconhecido', 'cliente') then
      v_base := v_base || jsonb_build_object('papel', 'parceiro');
    end if;
    if (v_base->>'nome') is null and (v_lojas->0->>'nome_contacto') is not null then
      v_base := v_base || jsonb_build_object('nome', v_lojas->0->>'nome_contacto');
    end if;
    return v_base || jsonb_build_object('lojas_que_representa', v_lojas);
  end if;
  -- Amigo / contacto pessoal do dono: marcado "pessoal" no painel, ou guardado no WhatsApp com nome e sem conta Bora.
  select papel, nome, nome_fonte into c from public.whatsapp_contacts where public.voz_tel9(numero) = v9 limit 1;
  if found and (c.papel = 'pessoal'
       or (c.nome_fonte = 'contacto_guardado' and coalesce(c.nome, '') <> '' and v_base->>'papel' = 'desconhecido')) then
    return jsonb_build_object('papel', 'amigo', 'nome', split_part(c.nome, ' ', 1),
      'nota', 'Contacto pessoal de quem gere o número (não é cliente). Conversa humana e curta, não vendes, não mexes em contas, e a equipa é avisada.');
  end if;
  return v_base;
end $$;
revoke all on function public.wa_quem_fala(text) from public, anon, authenticated;
grant execute on function public.wa_quem_fala(text) to service_role;

-- Também a ação de loja passa a respeitar o interruptor do painel.
create or replace function public._wa_acao_loja_ligada(p_acao text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select public._wa_acao_ligada(case when p_acao = 'produto_indisponivel' then 'produto_indisponivel' else 'fechar_loja' end)
$$;
revoke all on function public._wa_acao_loja_ligada(text) from public, anon, authenticated;
grant execute on function public._wa_acao_loja_ligada(text) to service_role;
