-- 20/12/2026 — escolhas-obrigatorias-todos-os-caminhos (pedido do Danilo via Claude.ai).
-- Caso: pedido do Rodrigo (32f3880d) com Menu McCrispy sem bebida nem acompanhamento.
-- O servidor não validava grupos obrigatórios. Isto acrescenta a validação SEM mexer
-- nas contas (_create_order_core fica igual) nem em preços/comissões/Stripe.
--
-- 1) _validar_escolhas_obrigatorias(p_input): recusa item cujo produto tem grupo
--    obrigatório (is_required ou min_choices >= 1, com pelo menos 1 opção disponível)
--    sem escolhas suficientes nesse grupo. Erro: 'ESCOLHA_OBRIGATORIA: Falta escolher: <grupo> (<produto>)'.
--    Salta quando payment_already_confirmed = true (só o servidor o pode dizer): o
--    dinheiro já foi cobrado, o pedido tem de nascer (nunca "pago sem pedido").
-- 2) create_order chama-a no topo (mesmo corpo de sempre depois).
-- 3) admin_menus_sem_grupos(): lista de produtos disponíveis com nome de menu/combo
--    sem nenhum grupo de opções (painel admin + teste automático).

create or replace function public._validar_escolhas_obrigatorias(p_input jsonb)
returns void
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  v_item   jsonb;
  v_pid    text;
  v_falta  record;
  v_itens  jsonb;
begin
  if coalesce((p_input->>'payment_already_confirmed')::boolean, false)
     and (auth.role() is null or auth.role() = 'service_role' or public.is_admin()) then
    return;
  end if;

  v_itens := coalesce(p_input->'items', '[]'::jsonb);
  if jsonb_typeof(v_itens) <> 'array' then
    return;
  end if;

  for v_item in select * from jsonb_array_elements(v_itens)
  loop
    v_pid := coalesce(v_item->>'productId', v_item->>'product_id');
    if v_pid is null or v_pid = '' then
      continue;
    end if;
    if coalesce((v_item->>'quantity')::numeric, 1) <= 0 then
      continue;
    end if;

    select pog.name as grupo, p.name as produto
      into v_falta
      from public.product_option_groups pog
      join public.products p on p.id = pog.product_id
     where pog.product_id = v_pid
       and (pog.is_required or coalesce(pog.min_choices, 0) >= 1)
       and exists (select 1 from public.product_option_items poi
                    where poi.group_id = pog.id and poi.is_available)
       and (
         select count(*)
           from jsonb_array_elements(
                  case when jsonb_typeof(v_item->'selected_options') = 'array'
                       then v_item->'selected_options' else '[]'::jsonb end) g
           cross join lateral jsonb_array_elements_text(coalesce(g.value->'items', '[]'::jsonb)) it(nome)
          where g.value->>'group' = pog.name
       ) < greatest(coalesce(pog.min_choices, 0), 1)
     order by pog.sort_order, pog.name
     limit 1;

    if found then
      raise exception 'ESCOLHA_OBRIGATORIA: Falta escolher: % (%)', v_falta.grupo, v_falta.produto
        using errcode = 'P0001';
    end if;
  end loop;
end;
$function$;

revoke all on function public._validar_escolhas_obrigatorias(jsonb) from public, anon, authenticated;

create or replace function public.create_order(p_input jsonb)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_uid  uuid := auth.uid();
  v_hash text;
  v_prev public.create_order_recentes;
  v_res  jsonb;
begin
  -- 20/12/2026: grupo obrigatório sem escolha → recusa com mensagem clara (antes de qualquer conta).
  perform public._validar_escolhas_obrigatorias(p_input);

  -- So o toque duplo em dinheiro do proprio cliente; o resto vai direto ao corpo de sempre.
  if v_uid is null or coalesce(p_input->>'payment_method', '') <> 'cash' then
    return public._create_order_core(p_input);
  end if;

  perform pg_advisory_xact_lock(hashtextextended('create_order:' || v_uid::text, 0));
  v_hash := md5(p_input::text);

  select * into v_prev
    from public.create_order_recentes r
   where r.user_id = v_uid and r.hash = v_hash
     and r.criado_em > now() - interval '60 seconds'
   order by r.criado_em desc
   limit 1;

  if found and exists (select 1 from public.orders o
                        where o.id = v_prev.order_id
                          and coalesce(o.status, '') not in ('cancelled', 'canceled')) then
    return v_prev.resultado || jsonb_build_object('repetido', true);
  end if;

  v_res := public._create_order_core(p_input);

  insert into public.create_order_recentes (user_id, hash, order_id, resultado)
  values (v_uid, v_hash, v_res->>'order_id', v_res);
  delete from public.create_order_recentes where criado_em < now() - interval '1 day';

  return v_res;
end $function$;

create or replace function public.admin_menus_sem_grupos()
returns table (restaurant_id text, loja text, product_id text, produto text, preco numeric)
language sql
stable
security definer
set search_path to 'public'
as $function$
  select r.id::text, r.name::text, p.id::text, p.name::text, p.price::numeric
    from public.products p
    join public.restaurants r on r.id = p.restaurant_id
   where p.is_available
     and p.name ~* '(menu|mcmenu|combo)'
     and not exists (select 1 from public.product_option_groups g where g.product_id = p.id)
     and (auth.role() = 'service_role' or public.is_admin())
   order by r.name, p.name;
$function$;

revoke all on function public.admin_menus_sem_grupos() from public, anon;
grant execute on function public.admin_menus_sem_grupos() to authenticated, service_role;
