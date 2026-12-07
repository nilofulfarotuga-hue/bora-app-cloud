-- Missão servidor-leve-2026-12-07, Bloco 2.  ⚠️ NÃO APLICADA EM PRODUÇÃO (a Claude.ai aplica e prova).
-- Aviso do Supabase "multiple_permissive_policies": várias regras PERMISSIVAS para o mesmo comando e papel
-- obrigam o Postgres a avaliar todas, em cada linha. Junta-se cada grupo numa só regra por papel, com OR.
--
-- Quem vê o quê NÃO muda:
--   * Regras PERMISSIVAS combinam-se sempre com OR (USING com USING, WITH CHECK com WITH CHECK),
--     por isso uma regra com (A OR B) é exatamente igual a duas regras A e B.
--   * Num UPDATE, uma regra sem WITH CHECK usa o USING como verificação: aqui escreve-se explícito.
--   * Regras antigas "TO public" valiam para anon E authenticated. Fica uma regra "TO authenticated" com
--     tudo o que valia para authenticated, e uma "…_anon" "TO anon" só com o que valia para anon.
--     Nenhum outro papel sem "bypass" tem privilégios nestas 5 tabelas (verificado a 07/12), por isso é exato.
--     (Não se usou uma só regra TO public com guarda: o anon não pode executar parceiro_minhas_lojas()
--      nem equipa_pode(), e o Postgres verifica a permissão da função mesmo que ela não chegue a correr.)
--   * Regras RESTRITIVAS (products_premio_checkin_oculto*, *_lista_permissao) ficam como estão.
-- Prova (rodada a 07/12 numa transação desfeita): contagens iguais antes/depois para cliente, estafeta
-- Valdemir, parceiro e anónimo — ver docs/missoes/servidor-leve-2026-12-07/RELATORIO-sessao-b.md e prova_bloco2_sem_trancas.sql.
-- Voltar atrás: regras antigas em public.bkp_policies_20261207 (cópia de 07/12) e no fim deste ficheiro.

begin;

-- ── orders ───────────────────────────────────────────────────────────────────────
drop policy if exists orders_insert_client  on public.orders;
drop policy if exists orders_insert_partner on public.orders;
create policy orders_insert_bloqueado on public.orders for insert to authenticated
  with check (false);

drop policy if exists orders_select_admin   on public.orders;
drop policy if exists orders_select_client  on public.orders;
drop policy if exists orders_select_driver  on public.orders;
drop policy if exists orders_select_partner on public.orders;
create policy orders_select on public.orders for select to authenticated
  using (
    (select is_admin())
    or ((select auth.uid()) = user_id)
    or exists (select 1 from public.drivers d
             where d.user_id = (select auth.uid())
               and ((d.id)::text = orders.assigned_driver_id or (d.user_id)::text = orders.assigned_driver_id
                 or (d.id)::text = orders.current_driver_offer_id or (d.user_id)::text = orders.current_driver_offer_id))
    or (restaurant_id in (select parceiro_minhas_lojas()))
  );

drop policy if exists orders_update_client  on public.orders;
drop policy if exists orders_update_driver  on public.orders;
drop policy if exists orders_update_partner on public.orders;
create policy orders_update on public.orders for update to authenticated
  using (exists (select 1 from public.drivers d
             where d.user_id = (select auth.uid())
               and ((d.id)::text = orders.assigned_driver_id or (d.user_id)::text = orders.assigned_driver_id
                 or (d.id)::text = orders.current_driver_offer_id or (d.user_id)::text = orders.current_driver_offer_id))
    or ((select auth.uid()) = user_id) or (restaurant_id in (select parceiro_minhas_lojas())))
  with check (exists (select 1 from public.drivers d
             where d.user_id = (select auth.uid())
               and ((d.id)::text = orders.assigned_driver_id or (d.user_id)::text = orders.assigned_driver_id
                 or (d.id)::text = orders.current_driver_offer_id or (d.user_id)::text = orders.current_driver_offer_id))
    or ((select auth.uid()) = user_id) or (restaurant_id in (select parceiro_minhas_lojas())));
create policy orders_update_anon on public.orders for update to anon
  using (exists (select 1 from public.drivers d
             where d.user_id = (select auth.uid())
               and ((d.id)::text = orders.assigned_driver_id or (d.user_id)::text = orders.assigned_driver_id
                 or (d.id)::text = orders.current_driver_offer_id or (d.user_id)::text = orders.current_driver_offer_id)))
  with check (exists (select 1 from public.drivers d
             where d.user_id = (select auth.uid())
               and ((d.id)::text = orders.assigned_driver_id or (d.user_id)::text = orders.assigned_driver_id
                 or (d.id)::text = orders.current_driver_offer_id or (d.user_id)::text = orders.current_driver_offer_id)));

-- ── products ─────────────────────────────────────────────────────────────────────
drop policy if exists products_delete_admin on public.products;
drop policy if exists products_delete_owner on public.products;
create policy products_delete on public.products for delete to authenticated
  using (is_admin() or ((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id)));
create policy products_delete_anon on public.products for delete to anon
  using (((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id)));

drop policy if exists products_equipa_menu_insert   on public.products;
drop policy if exists products_insert_owner         on public.products;
drop policy if exists products_write_own_restaurant on public.products;
create policy products_insert on public.products for insert to authenticated
  with check (((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id))
    or (equipa_pode(restaurant_id, 'menu'::text)
         or restaurant_id in (select restaurants.id from public.restaurants where restaurants.user_ = (select auth.uid()))
         or is_admin()));
create policy products_insert_anon on public.products for insert to anon
  with check (((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id)));

drop policy if exists products_equipa_menu_update    on public.products;
drop policy if exists products_update_own_restaurant on public.products;
drop policy if exists products_update_owner          on public.products;
create policy products_update on public.products for update to authenticated
  using (((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id))
    or (equipa_pode(restaurant_id, 'menu'::text)
         or restaurant_id in (select restaurants.id from public.restaurants where restaurants.user_ = (select auth.uid()))
         or is_admin()))
  with check (((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id))
    or (equipa_pode(restaurant_id, 'menu'::text)
         or restaurant_id in (select restaurants.id from public.restaurants where restaurants.user_ = (select auth.uid()))
         or is_admin()));
create policy products_update_anon on public.products for update to anon
  using (((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id)))
  with check (((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id)));

-- ── restaurants ──────────────────────────────────────────────────────────────────
drop policy if exists restaurants_block_direct_insert           on public.restaurants;
drop policy if exists restaurants_insert_admin_only             on public.restaurants;
drop policy if exists restaurants_insert_service_role_only      on public.restaurants;
drop policy if exists restaurants_insert_via_edge_function_only on public.restaurants;
create policy restaurants_insert on public.restaurants for insert to authenticated
  with check ((((select auth.jwt()) ->> 'role'::text) = 'service_role'::text) or is_admin());
create policy restaurants_insert_anon on public.restaurants for insert to anon
  with check ((((select auth.jwt()) ->> 'role'::text) = 'service_role'::text));

-- ── drivers ──────────────────────────────────────────────────────────────────────
drop policy if exists admin_select_all_drivers on public.drivers;
drop policy if exists drivers_select_own       on public.drivers;
create policy drivers_select on public.drivers for select to authenticated
  using (is_admin() or (user_id = (select auth.uid())));
create policy drivers_select_anon on public.drivers for select to anon
  using (is_admin());

-- As duas regras de UPDATE já eram "TO public": junta-se numa só, também TO public.
drop policy if exists admin_update_all_drivers on public.drivers;
drop policy if exists drivers_update_own       on public.drivers;
create policy drivers_update on public.drivers for update to public
  using (is_admin() or (user_id = (select auth.uid())))
  with check (is_admin() or ((user_id = (select auth.uid()))
        and ((approval_status = 'pending'::text)
             or ((approval_status = 'approved'::text) and ((is_banned = false) or (is_banned is null)) and (deleted_at is null)))));

-- ── driver_transactions ──────────────────────────────────────────────────────────
drop policy if exists driver_transactions_select_admin on public.driver_transactions;
drop policy if exists driver_transactions_self_read    on public.driver_transactions;
create policy driver_transactions_select on public.driver_transactions for select to authenticated
  using ((select is_admin()) or (driver_id = (select auth.uid())));
create policy driver_transactions_select_anon on public.driver_transactions for select to anon
  using ((driver_id = (select auth.uid())));

commit;

-- ─────────────────────────────────────────────────────────────────────────────────
-- VOLTAR ATRÁS (recria as regras antigas tal como estavam a 07/12/2026 06:00 UTC):
-- begin;
-- drop policy if exists orders_insert_bloqueado on public.orders;
-- drop policy if exists orders_select on public.orders;
-- drop policy if exists orders_update on public.orders;
-- drop policy if exists orders_update_anon on public.orders;
-- drop policy if exists products_delete on public.products;
-- drop policy if exists products_delete_anon on public.products;
-- drop policy if exists products_insert on public.products;
-- drop policy if exists products_insert_anon on public.products;
-- drop policy if exists products_update on public.products;
-- drop policy if exists products_update_anon on public.products;
-- drop policy if exists restaurants_insert on public.restaurants;
-- drop policy if exists restaurants_insert_anon on public.restaurants;
-- drop policy if exists drivers_select on public.drivers;
-- drop policy if exists drivers_select_anon on public.drivers;
-- drop policy if exists drivers_update on public.drivers;
-- drop policy if exists driver_transactions_select on public.driver_transactions;
-- drop policy if exists driver_transactions_select_anon on public.driver_transactions;
-- create policy orders_insert_client on public.orders for insert to authenticated with check (false);
-- create policy orders_insert_partner on public.orders for insert to authenticated with check (false);
-- create policy orders_select_admin on public.orders for select to authenticated using ((select is_admin()));
-- create policy orders_select_client on public.orders for select to authenticated using (((select auth.uid()) = user_id));
-- create policy orders_select_driver on public.orders for select to authenticated using (exists (select 1 from drivers d where d.user_id = (select auth.uid()) and ((d.id)::text = orders.assigned_driver_id or (d.user_id)::text = orders.assigned_driver_id or (d.id)::text = orders.current_driver_offer_id or (d.user_id)::text = orders.current_driver_offer_id)));
-- create policy orders_select_partner on public.orders for select to authenticated using ((restaurant_id in (select parceiro_minhas_lojas())));
-- create policy orders_update_client on public.orders for update to authenticated using (((select auth.uid()) = user_id)) with check (((select auth.uid()) = user_id));
-- create policy orders_update_driver on public.orders for update to public using (exists (select 1 from drivers d where d.user_id = (select auth.uid()) and ((d.id)::text = orders.assigned_driver_id or (d.user_id)::text = orders.assigned_driver_id or (d.id)::text = orders.current_driver_offer_id or (d.user_id)::text = orders.current_driver_offer_id)));
-- create policy orders_update_partner on public.orders for update to authenticated using ((restaurant_id in (select parceiro_minhas_lojas()))) with check ((restaurant_id in (select parceiro_minhas_lojas())));
-- create policy products_delete_admin on public.products for delete to authenticated using (is_admin());
-- create policy products_delete_owner on public.products for delete to public using (((select auth.uid()) = (select restaurants.user_id from restaurants where restaurants.id = products.restaurant_id)));
-- create policy products_equipa_menu_insert on public.products for insert to authenticated with check (equipa_pode(restaurant_id, 'menu'::text));
-- create policy products_insert_owner on public.products for insert to public with check (((select auth.uid()) = (select restaurants.user_id from restaurants where restaurants.id = products.restaurant_id)));
-- create policy products_write_own_restaurant on public.products for insert to authenticated with check (((restaurant_id in (select restaurants.id from restaurants where restaurants.user_ = (select auth.uid()))) or is_admin()));
-- create policy products_equipa_menu_update on public.products for update to authenticated using (equipa_pode(restaurant_id, 'menu'::text)) with check (equipa_pode(restaurant_id, 'menu'::text));
-- create policy products_update_own_restaurant on public.products for update to authenticated using (((restaurant_id in (select restaurants.id from restaurants where restaurants.user_ = (select auth.uid()))) or is_admin())) with check (((restaurant_id in (select restaurants.id from restaurants where restaurants.user_ = (select auth.uid()))) or is_admin()));
-- create policy products_update_owner on public.products for update to public using (((select auth.uid()) = (select restaurants.user_id from restaurants where restaurants.id = products.restaurant_id))) with check (((select auth.uid()) = (select restaurants.user_id from restaurants where restaurants.id = products.restaurant_id)));
-- create policy restaurants_block_direct_insert on public.restaurants for insert to public with check (false);
-- create policy restaurants_insert_admin_only on public.restaurants for insert to authenticated with check (is_admin());
-- create policy restaurants_insert_service_role_only on public.restaurants for insert to public with check ((((select auth.jwt()) ->> 'role'::text) = 'service_role'::text));
-- create policy restaurants_insert_via_edge_function_only on public.restaurants for insert to public with check (false);
-- create policy admin_select_all_drivers on public.drivers for select to public using (is_admin());
-- create policy drivers_select_own on public.drivers for select to authenticated using ((user_id = (select auth.uid())));
-- create policy admin_update_all_drivers on public.drivers for update to public using (is_admin()) with check (is_admin());
-- create policy drivers_update_own on public.drivers for update to public using ((user_id = (select auth.uid()))) with check (((user_id = (select auth.uid())) and ((approval_status = 'pending'::text) or ((approval_status = 'approved'::text) and ((is_banned = false) or (is_banned is null)) and (deleted_at is null)))));
-- create policy driver_transactions_select_admin on public.driver_transactions for select to authenticated using ((select is_admin()));
-- create policy driver_transactions_self_read on public.driver_transactions for select to public using ((driver_id = (select auth.uid())));
-- commit;
