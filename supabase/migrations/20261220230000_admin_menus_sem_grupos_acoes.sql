-- 20/12/2026 — escolhas-obrigatorias: ações do painel admin sobre menus/combos sem grupos de escolha.
-- Aplicar fora das horas dos pedidos (regra 15 do AGENTS.md): depois das 22:30 de Lisboa.
-- Depende de public._admin_op_guard() e de public.admin_menus_sem_grupos() (migração 20261220190000).

-- Esconder um produto (is_available = false), com auditoria antes/depois. Nunca apaga.
create or replace function public.admin_menu_esconder(p_product_id text, p_motivo text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_admin record;
  v_antes boolean;
begin
  select admin_id, admin_email into v_admin from public._admin_op_guard();
  select is_available into v_antes from public.products where id = p_product_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'Produto não encontrado.');
  end if;
  update public.products set is_available = false where id = p_product_id;
  insert into public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id_text, details)
  values (v_admin.admin_id, v_admin.admin_email, 'menu_sem_grupos_escondido', 'product', p_product_id,
          jsonb_build_object('antes', jsonb_build_object('is_available', v_antes),
                             'depois', jsonb_build_object('is_available', false),
                             'motivo', coalesce(p_motivo, 'menu sem grupos de escolha')));
  return jsonb_build_object('ok', true);
end;
$function$;

-- Copiar os grupos (e itens) de outro produto da MESMA loja. Recusa se o destino já tem grupos.
create or replace function public.admin_menu_copiar_grupos(p_destino text, p_origem text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_admin record;
  v_loja_d text;
  v_loja_o text;
  g record;
  v_novo text;
  v_grupos int := 0;
begin
  select admin_id, admin_email into v_admin from public._admin_op_guard();
  select restaurant_id into v_loja_d from public.products where id = p_destino;
  if not found then return jsonb_build_object('ok', false, 'erro', 'Produto de destino não encontrado.'); end if;
  select restaurant_id into v_loja_o from public.products where id = p_origem;
  if not found then return jsonb_build_object('ok', false, 'erro', 'Produto de origem não encontrado.'); end if;
  if v_loja_d is distinct from v_loja_o then
    return jsonb_build_object('ok', false, 'erro', 'Só se copia de um produto da mesma loja.');
  end if;
  if exists (select 1 from public.product_option_groups where product_id = p_destino) then
    return jsonb_build_object('ok', false, 'erro', 'O produto de destino já tem grupos de escolha.');
  end if;

  for g in select * from public.product_option_groups where product_id = p_origem order by sort_order, name
  loop
    v_novo := gen_random_uuid()::text;
    insert into public.product_option_groups
      (id, product_id, name, description, is_required, min_choices, max_choices, sort_order,
       input_tipo, input_max_len, input_min, input_max)
    values (v_novo, p_destino, g.name, g.description, g.is_required, g.min_choices, g.max_choices, g.sort_order,
            g.input_tipo, g.input_max_len, g.input_min, g.input_max);
    insert into public.product_option_items (group_id, name, price_add, is_available, sort_order, deposit_units)
    select v_novo, i.name, i.price_add, i.is_available, i.sort_order, i.deposit_units
      from public.product_option_items i where i.group_id = g.id;
    v_grupos := v_grupos + 1;
  end loop;

  if v_grupos = 0 then
    return jsonb_build_object('ok', false, 'erro', 'O produto de origem não tem grupos para copiar.');
  end if;

  insert into public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id_text, details)
  values (v_admin.admin_id, v_admin.admin_email, 'menu_grupos_copiados', 'product', p_destino,
          jsonb_build_object('origem', p_origem, 'grupos', v_grupos));
  return jsonb_build_object('ok', true, 'grupos', v_grupos);
end;
$function$;

revoke all on function public.admin_menu_esconder(text, text) from public, anon;
revoke all on function public.admin_menu_copiar_grupos(text, text) from public, anon;
grant execute on function public.admin_menu_esconder(text, text) to authenticated;
grant execute on function public.admin_menu_copiar_grupos(text, text) to authenticated;
