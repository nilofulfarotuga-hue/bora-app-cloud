-- Missão estafeta-nao-se-engana (14/12/2026), bloco B4: painel admin (PT-BR).
-- Três funções só para o painel, todas atrás de public._admin_op_guard():
--   1. admin_produto_tamanho(produto)   → "Tamanho detectado" + outros tamanhos do mesmo produto na loja (só leitura).
--   2. admin_opcao_grupo_mover(grupo, subir) → setas ↑/↓ que trocam a ordem (sort_order) de dois grupos
--      do mesmo produto. Mexe só em sort_order; fica no admin_audit_log.
--   3. admin_trocas_tamanho(dias)       → página "Trocas de tamanho": pedidos em que o talão mostrou outro
--      tamanho (order_receipts_v2.receipt_parsed->alertas_tamanho) ou em que o estafeta respondeu ao aviso
--      (order_lifecycle_errors, component 'talao_tamanho'). Só leitura.
-- Não toca em preços, valores cobrados nem pagos. APLICAR FORA das horas dos pedidos (AGENTS.md regra 15).
-- Depende de 20261214182806 (tamanho_do_produto, nome_base_produto).

create or replace function public.admin_produto_tamanho(p_product_id text)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p record; res jsonb;
begin
  perform public._admin_op_guard();
  select id, name, restaurant_id into p from products where id = p_product_id;
  if p.id is null then return jsonb_build_object('ok', false, 'erro', 'Produto não encontrado.'); end if;
  select jsonb_build_object(
      'ok', true,
      'tamanho', public.tamanho_do_produto(p.name),
      'nome_base', public.nome_base_produto(p.name),
      'outros', coalesce((
         select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name,
                                             'tamanho', public.tamanho_do_produto(s.name),
                                             'disponivel', s.is_available)
                          order by s.name)
         from products s
         where s.restaurant_id = p.restaurant_id
           and s.id <> p.id
           and public.nome_base_produto(s.name) = public.nome_base_produto(p.name)
           and public.tamanho_do_produto(s.name) is not null
           and public.tamanho_do_produto(s.name) is distinct from public.tamanho_do_produto(p.name)
      ), '[]'::jsonb))
  into res;
  return res;
end $$;

revoke all on function public.admin_produto_tamanho(text) from public, anon;
grant execute on function public.admin_produto_tamanho(text) to authenticated, service_role;

create or replace function public.admin_opcao_grupo_mover(p_group_id text, p_subir boolean)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_admin record;
  g record;
  ids text[];
  pos int;
  alvo int;
begin
  select admin_id, admin_email into v_admin from public._admin_op_guard();
  select id, product_id, name, sort_order into g from product_option_groups where id = p_group_id;
  if g.id is null then return jsonb_build_object('ok', false, 'erro', 'Grupo não encontrado.'); end if;

  -- A ordem que o cliente e o estafeta veem (sort_order, depois nome, depois id).
  select array_agg(id order by sort_order, name, id) into ids
    from product_option_groups where product_id = g.product_id;
  pos := array_position(ids, g.id);
  alvo := case when p_subir then pos - 1 else pos + 1 end;
  if alvo < 1 or alvo > array_length(ids, 1) then
    return jsonb_build_object('ok', false, 'erro',
      case when p_subir then 'Já é o primeiro.' else 'Já é o último.' end);
  end if;
  ids[pos] := ids[alvo];
  ids[alvo] := g.id;

  -- Regrava 1..n para não haver lugares repetidos (havia grupos com o mesmo sort_order).
  update product_option_groups x
     set sort_order = o.n, updated_at = now()
    from unnest(ids) with ordinality as o(id, n)
   where x.id = o.id and x.sort_order is distinct from o.n::int;

  insert into admin_audit_log (admin_id, admin_email, action, entity_type, entity_id_text, details)
  values (v_admin.admin_id, v_admin.admin_email, 'opcao_grupo_movido', 'product_option_group', g.id,
          jsonb_build_object('produto', g.product_id, 'grupo', g.name,
                             'de', pos, 'para', alvo, 'subir', p_subir));
  return jsonb_build_object('ok', true, 'lugar', alvo);
end $$;

revoke all on function public.admin_opcao_grupo_mover(text, boolean) from public, anon;
grant execute on function public.admin_opcao_grupo_mover(text, boolean) to authenticated, service_role;

create or replace function public.admin_trocas_tamanho(p_dias int default 30)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare res jsonb; desde timestamptz := now() - make_interval(days => greatest(1, least(coalesce(p_dias, 30), 365)));
begin
  perform public._admin_op_guard();
  with talao as (
    select distinct on (r.order_id) r.order_id, r.created_at, r.receipt_parsed->'alertas_tamanho' as alertas
      from order_receipts_v2 r
     where r.created_at >= desde
       and jsonb_typeof(r.receipt_parsed->'alertas_tamanho') = 'array'
       and jsonb_array_length(r.receipt_parsed->'alertas_tamanho') > 0
     order by r.order_id, r.created_at desc
  ),
  escolha as (
    select distinct on (e.order_id) e.order_id, e.occurred_at,
           e.context->>'escolha' as escolha, e.context->'alertas' as alertas,
           e.context->>'driver_id' as driver_id
      from order_lifecycle_errors e
     where e.component = 'talao_tamanho' and e.occurred_at >= desde
     order by e.order_id, e.occurred_at desc
  ),
  pedidos as (
    select order_id from talao union select order_id from escolha
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'order_id', o.id,
      'quando', coalesce(es.occurred_at, t.created_at, o.created_at),
      'loja', rs.name,
      'estafeta', coalesce(d.name, '—'),
      'alertas', coalesce(t.alertas, es.alertas, '[]'::jsonb),
      'escolha', es.escolha,
      'diferenca_cents', (select coalesce(sum((a->>'diferenca_cents')::int), 0)
                            from jsonb_array_elements(coalesce(t.alertas, es.alertas, '[]'::jsonb)) a
                           where (a->>'diferenca_cents') ~ '^-?\d+$')
    ) order by coalesce(es.occurred_at, t.created_at, o.created_at) desc), '[]'::jsonb)
  into res
  from pedidos pd
  join orders o on o.id = pd.order_id
  left join talao t on t.order_id = pd.order_id
  left join escolha es on es.order_id = pd.order_id
  left join restaurants rs on rs.id = o.restaurant_id
  left join drivers d on d.user_id::text = coalesce(es.driver_id, o.assigned_driver_id);
  return res;
end $$;

revoke all on function public.admin_trocas_tamanho(int) from public, anon;
grant execute on function public.admin_trocas_tamanho(int) to authenticated, service_role;
