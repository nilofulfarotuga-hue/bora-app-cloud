-- ⚠️ NÃO CORRER EM PRODUÇÃO (aviso da sessão B, 07/12/2026): este script faz DROP/CREATE POLICY dentro de uma
-- transação. Isso tranca orders/products/restaurants/drivers até ao fim. Uma prova igual trancou estas tabelas
-- ~3,5 min a 07/12 (05:58–06:01 UTC) quando o MCP caiu a meio. Usar prova_bloco2_sem_trancas.sql (só leitura).
-- Prova do Bloco 2 (servidor-leve-2026-12-07): corre a proposta PROPOSTA_20261207_servidor_leve_b2_rls_juntar_regras.sql DENTRO de uma transação
-- que acaba sempre em RAISE EXCEPTION (= ROLLBACK). Nada fica aplicado. A mensagem do erro traz
-- as contagens antes/depois para cliente, estafeta Valdemir, parceiro e anónimo. Correr pelo MCP
-- (execute_sql) e aprovar a pergunta do servidor; comparar cada par antes:/depois:.
do $prova$
declare
  r text := '';
  ids text[] := array['4abf0e49-d44b-4356-9e17-9126f5988581','e355fde0-b634-48ba-bce1-e2a4466c4cc2','6d9a1fe4-1898-4197-9191-efff49d0e1db', null];
  nomes text[] := array['cliente','estafeta_valdemir','parceiro','anonimo'];
  tabs text[] := array['orders','products','restaurants','drivers'];
  fase text; t text; i int; n bigint;
begin
  set local lock_timeout = '3s';
  set local statement_timeout = '60s';
  foreach fase in array array['antes','depois'] loop
    if fase = 'depois' then
      

drop policy if exists admin_select_all_drivers on public.drivers;
drop policy if exists drivers_select_own        on public.drivers;
create policy drivers_select on public.drivers
  for select to authenticated
  using (is_admin() or (user_id = (select auth.uid())));
create policy drivers_select_anon on public.drivers
  for select to anon
  using (is_admin());

drop policy if exists admin_update_all_drivers on public.drivers;
drop policy if exists drivers_update_own       on public.drivers;
create policy drivers_update on public.drivers
  for update to public
  using (is_admin() or (user_id = (select auth.uid())))
  with check (
    is_admin()
    or ((user_id = (select auth.uid()))
        and ((approval_status = 'pending'::text)
             or ((approval_status = 'approved'::text)
                 and ((is_banned = false) or (is_banned is null))
                 and (deleted_at is null))))
  );

drop policy if exists orders_insert_client  on public.orders;
drop policy if exists orders_insert_partner on public.orders;
create policy orders_insert_bloqueado on public.orders
  for insert to authenticated
  with check (false);

drop policy if exists orders_select_admin   on public.orders;
drop policy if exists orders_select_client  on public.orders;
drop policy if exists orders_select_driver  on public.orders;
drop policy if exists orders_select_partner on public.orders;
create policy orders_select on public.orders
  for select to authenticated
  using (
    (select is_admin())
    or ((select auth.uid()) = user_id)
    or (exists (select 1 from public.drivers d
                 where d.user_id = (select auth.uid())
                   and ((d.id)::text = orders.assigned_driver_id
                        or (d.user_id)::text = orders.assigned_driver_id
                        or (d.id)::text = orders.current_driver_offer_id
                        or (d.user_id)::text = orders.current_driver_offer_id)))
    or (restaurant_id in (select parceiro_minhas_lojas()))
  );

drop policy if exists orders_update_client  on public.orders;
drop policy if exists orders_update_driver  on public.orders;
drop policy if exists orders_update_partner on public.orders;
create policy orders_update on public.orders
  for update to authenticated
  using (
    ((select auth.uid()) = user_id)
    or (exists (select 1 from public.drivers d
                 where d.user_id = (select auth.uid())
                   and ((d.id)::text = orders.assigned_driver_id
                        or (d.user_id)::text = orders.assigned_driver_id
                        or (d.id)::text = orders.current_driver_offer_id
                        or (d.user_id)::text = orders.current_driver_offer_id)))
    or (restaurant_id in (select parceiro_minhas_lojas()))
  )
  with check (
    ((select auth.uid()) = user_id)
    or (exists (select 1 from public.drivers d
                 where d.user_id = (select auth.uid())
                   and ((d.id)::text = orders.assigned_driver_id
                        or (d.user_id)::text = orders.assigned_driver_id
                        or (d.id)::text = orders.current_driver_offer_id
                        or (d.user_id)::text = orders.current_driver_offer_id)))
    or (restaurant_id in (select parceiro_minhas_lojas()))
  );
create policy orders_update_anon on public.orders
  for update to anon
  using (exists (select 1 from public.drivers d
                  where d.user_id = (select auth.uid())
                    and ((d.id)::text = orders.assigned_driver_id
                         or (d.user_id)::text = orders.assigned_driver_id
                         or (d.id)::text = orders.current_driver_offer_id
                         or (d.user_id)::text = orders.current_driver_offer_id)));

drop policy if exists products_delete_admin on public.products;
drop policy if exists products_delete_owner on public.products;
create policy products_delete on public.products
  for delete to authenticated
  using (
    is_admin()
    or ((select auth.uid()) = (select restaurants.user_id from public.restaurants
                                where restaurants.id = products.restaurant_id))
  );
create policy products_delete_anon on public.products
  for delete to anon
  using ((select auth.uid()) = (select restaurants.user_id from public.restaurants
                                 where restaurants.id = products.restaurant_id));

drop policy if exists products_equipa_menu_insert   on public.products;
drop policy if exists products_insert_owner         on public.products;
drop policy if exists products_write_own_restaurant on public.products;
create policy products_insert on public.products
  for insert to authenticated
  with check (
    equipa_pode(restaurant_id, 'menu'::text)
    or ((select auth.uid()) = (select restaurants.user_id from public.restaurants
                                where restaurants.id = products.restaurant_id))
    or ((restaurant_id in (select restaurants.id from public.restaurants
                            where restaurants.user_ = (select auth.uid())))
        or is_admin())
  );
create policy products_insert_anon on public.products
  for insert to anon
  with check ((select auth.uid()) = (select restaurants.user_id from public.restaurants
                                      where restaurants.id = products.restaurant_id));

drop policy if exists products_equipa_menu_update   on public.products;
drop policy if exists products_update_own_restaurant on public.products;
drop policy if exists products_update_owner          on public.products;
create policy products_update on public.products
  for update to authenticated
  using (
    equipa_pode(restaurant_id, 'menu'::text)
    or ((restaurant_id in (select restaurants.id from public.restaurants
                            where restaurants.user_ = (select auth.uid())))
        or is_admin())
    or ((select auth.uid()) = (select restaurants.user_id from public.restaurants
                                where restaurants.id = products.restaurant_id))
  )
  with check (
    equipa_pode(restaurant_id, 'menu'::text)
    or ((restaurant_id in (select restaurants.id from public.restaurants
                            where restaurants.user_ = (select auth.uid())))
        or is_admin())
    or ((select auth.uid()) = (select restaurants.user_id from public.restaurants
                                where restaurants.id = products.restaurant_id))
  );
create policy products_update_anon on public.products
  for update to anon
  using ((select auth.uid()) = (select restaurants.user_id from public.restaurants
                                 where restaurants.id = products.restaurant_id))
  with check ((select auth.uid()) = (select restaurants.user_id from public.restaurants
                                      where restaurants.id = products.restaurant_id));

drop policy if exists restaurants_block_direct_insert          on public.restaurants;
drop policy if exists restaurants_insert_admin_only            on public.restaurants;
drop policy if exists restaurants_insert_service_role_only     on public.restaurants;
drop policy if exists restaurants_insert_via_edge_function_only on public.restaurants;
create policy restaurants_insert on public.restaurants
  for insert to authenticated
  with check (
    is_admin()
    or (((select auth.jwt()) ->> 'role'::text) = 'service_role'::text)
  );
create policy restaurants_insert_anon on public.restaurants
  for insert to anon
  with check ((((select auth.jwt()) ->> 'role'::text) = 'service_role'::text));


      r := r || ' | politicas_depois=' || (select count(*) from pg_policies where schemaname='public' and tablename = any(tabs));
    else
      r := r || 'politicas_antes=' || (select count(*) from pg_policies where schemaname='public' and tablename = any(tabs));
    end if;
    for i in 1..4 loop
      if ids[i] is null then
        perform set_config('request.jwt.claims', '{"role":"anon"}', true);
        perform set_config('request.jwt.claim.sub', '', true);
        set local role anon;
      else
        perform set_config('request.jwt.claims', json_build_object('sub', ids[i], 'role', 'authenticated')::text, true);
        perform set_config('request.jwt.claim.sub', ids[i], true);
        set local role authenticated;
      end if;
      foreach t in array tabs loop
        execute format('select count(*) from public.%I', t) into n;
        r := r || ' | ' || fase || ':' || nomes[i] || ':' || t || '=' || n;
      end loop;
      reset role;
    end loop;
  end loop;
  raise exception 'PROVA_ROLLBACK %', r;
end
$prova$;