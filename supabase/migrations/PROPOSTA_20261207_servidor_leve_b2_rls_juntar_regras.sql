-- Missão servidor-leve-2026-12-07 · Bloco 2 — regras de acesso repetidas.
--
-- NÃO APLICADA EM PRODUÇÃO (ordem da missão): fica no ramo; a Claude.ai aplica e prova.
-- Provada por SELECT dentro de uma transação desfeita (ROLLBACK) a 07/12/2026:
-- contagens iguais antes/depois para cliente, estafeta Valdemir, parceiro e anónimo
-- (tabela em docs/missoes/servidor-leve-2026-12-07/RELATORIO.md).
--
-- Regra: regras PERMISSIVE do mesmo comando e papel juntam-se numa só com OR.
-- Postgres já faz o OR entre permissivas; com uma só, avalia a expressão uma vez
-- e o aviso "multiple_permissive_policies" desaparece. Quem vê o quê não muda:
--   * USING novo = OR dos USING antigos;
--   * WITH CHECK novo = OR dos (WITH CHECK, ou USING quando não havia CHECK);
--   * uma regra antiga "TO public" (anon + authenticated) parte em duas:
--     a parte authenticated entra no OR; a parte anon fica numa regra "_anon"
--     com a mesma expressão de antes (assim o anónimo continua exatamente igual).
-- As expressões copiam-se tal e qual de pg_policies (07/12/2026, 06:00 UTC).
-- Cópia das regras antigas já existe em bkp_policies_20261207.

begin;
set local lock_timeout = '3s';

-- ───────────────────────── drivers ─────────────────────────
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

-- ───────────────────────── orders (zona protegida: só por ordem da missão) ─────────────────────────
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
-- A antiga orders_update_driver era "TO public": a parte anon fica igual.
create policy orders_update_anon on public.orders
  for update to anon
  using (exists (select 1 from public.drivers d
                  where d.user_id = (select auth.uid())
                    and ((d.id)::text = orders.assigned_driver_id
                         or (d.user_id)::text = orders.assigned_driver_id
                         or (d.id)::text = orders.current_driver_offer_id
                         or (d.user_id)::text = orders.current_driver_offer_id)));

-- ───────────────────────── products ─────────────────────────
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

-- ───────────────────────── restaurants ─────────────────────────
-- 4 regras de INSERT (duas eram "false"): fica service_role pelo JWT, e admin.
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

commit;
