-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Regra do Danilo 07/12/2026: quando o cliente diz ao robô que a morada/indicação está errada,
-- o robô pergunta a certa e ATUALIZA NA HORA (sem esperar aprovação da equipa).
create or replace function public.agent_aplicar_entrega(p_action_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  a support_pending_actions;
  o orders;
  v_ref text;
  v_novo text;
  v_notas text;
  v_res jsonb;
begin
  select * into a from support_pending_actions where id = p_action_id;
  if not found then return jsonb_build_object('ok',false,'erro','acao_nao_existe'); end if;
  if a.action_type not in ('UPDATE_DELIVERY_ADDRESS','UPDATE_DELIVERY_INSTRUCTIONS') then
    return jsonb_build_object('ok',false,'erro','tipo_nao_suportado');
  end if;

  v_ref := lower(trim(both ' #' from coalesce(a.action_payload->>'order_id','')));
  if length(v_ref) < 6 then
    v_res := jsonb_build_object('ok',false,'erro','pedido_nao_indicado');
  else
    select * into o from orders
     where user_id::text = a.user_id::text
       and (id::text = v_ref or id::text like v_ref || '%')
     order by created_at desc limit 1;
    if not found then
      v_res := jsonb_build_object('ok',false,'erro','pedido_nao_encontrado');
    elsif o.status in ('delivered','cancelled','rejected') then
      v_res := jsonb_build_object('ok',false,'erro','pedido_ja_fechado','estado',o.status);
    elsif a.action_type = 'UPDATE_DELIVERY_INSTRUCTIONS' then
      v_novo := left(trim(coalesce(a.action_payload->>'new_value', a.action_payload->>'new_instructions','')), 300);
      if v_novo = '' then
        v_res := jsonb_build_object('ok',false,'erro','texto_vazio');
      else
        update orders set customer_notes = v_novo where id = o.id;
        v_res := jsonb_build_object('ok',true,'aplicado',true,'pedido',o.id,'notas_antes',o.customer_notes,'notas_agora',v_novo);
      end if;
    else
      v_novo := left(trim(coalesce(a.action_payload->>'new_address','')), 300);
      if v_novo = '' then
        v_res := jsonb_build_object('ok',false,'erro','morada_vazia');
      else
        v_notas := left('MORADA CORRIGIDA PELO CLIENTE: ' || v_novo ||
                   coalesce(nullif(' | ' || coalesce(o.customer_notes,''), ' | '), ''), 500);
        update orders set dropoff_address = v_novo, dropoff_street = v_novo, customer_notes = v_notas where id = o.id;
        v_res := jsonb_build_object('ok',true,'aplicado',true,'pedido',o.id,'morada_antes',o.dropoff_address,'morada_agora',v_novo,
                   'aviso','O pino do mapa fica onde estava; a morada escrita e a nota ao estafeta já estão certas.');
        begin
          perform notify_admin_event('morada_corrigida_cliente','high',
            'Morada corrigida pelo cliente no suporte (pedido #' || upper(left(o.id::text,6)) || '): ' || v_novo ||
            ' — antes: ' || coalesce(o.dropoff_address,'?') || '. Confirma se o pino do mapa precisa de mudar.',
            'order', o.id::text, jsonb_build_object('antes',o.dropoff_address,'agora',v_novo), '/admin/orders');
        exception when others then null; end;
      end if;
    end if;
  end if;

  update support_pending_actions
     set status = case when (v_res->>'ok')::boolean then 'executed' else status end,
         executed_at = case when (v_res->>'ok')::boolean then now() else executed_at end,
         reviewed_at = case when (v_res->>'ok')::boolean then now() else reviewed_at end,
         execution_result = v_res
   where id = p_action_id;
  return v_res;
end $$;

revoke all on function public.agent_aplicar_entrega(uuid) from public, anon, authenticated;
grant execute on function public.agent_aplicar_entrega(uuid) to service_role;

update support_skills set version = coalesce(version,0)+1, updated_at = now(), playbook_md =
'## UPDATE_DELIVERY_ADDRESS (regra do Danilo 07/12/2026: atualiza NA HORA)

Quando activar: o cliente diz que a morada está errada, que se esqueceu de pôr a morada certa, ou que é noutro sítio.

Passos:
1. Identifica o pedido (código curto #XXXXXX ou agent_get_user_orders_summary).
2. Se o cliente ainda não disse a morada certa, PERGUNTA qual é (rua, número, andar ou o sítio exato).
3. Se a morada do pedido já é o mesmo sítio e só falta o pormenor (ex.: "urgências do hospital", "2.º esquerdo", "portaria"), usa UPDATE_DELIVERY_INSTRUCTIONS com o texto novo + o que já estava na nota (ex.: manter "SEM TALHERES").
4. Se é outro sítio, usa UPDATE_DELIVERY_ADDRESS com a morada completa.
5. A mudança fica feita NA HORA. Responde: "Já está! Atualizei o teu pedido: ..." Nunca digas que fica à espera de aprovação.
6. Se a ferramenta devolver erro (pedido entregue/cancelado), explica com simpatia.

Morada fora da Guarda (mais de 15 km) → não muda; explica que só entregamos na Guarda.'
where skill_name = 'UPDATE_DELIVERY_ADDRESS';

update support_skills set version = coalesce(version,0)+1, updated_at = now(),
  mode = case when mode = 'write_shadow' then mode else mode end,
  playbook_md = coalesce(playbook_md,'') || E'\n\nREGRA 07/12/2026 (Danilo): a mudança das instruções de entrega fica feita NA HORA. Mantém o que já estava na nota (ex.: "SEM TALHERES") e junta o novo. Responde "Já está!", nunca "à espera de aprovação".'
where skill_name = 'UPDATE_DELIVERY_INSTRUCTIONS';
