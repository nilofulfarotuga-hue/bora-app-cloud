-- Missão whatsapp-bora-sabe-tudo-2026-12-08: wa_cliente_pedido aceita o código curto do pedido (8 caracteres, como a
-- voz_pedidos_recentes o mostra), só em pedidos deste número dos últimos 14 dias. (Mesmo texto que ficou no ficheiro
-- 20261208123000, que foi corrigido antes do commit.)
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
