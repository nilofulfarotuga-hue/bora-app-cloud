-- 1) Tabelas de apoio (regras novas e regras que a migração apaga):
drop table if exists public.bkp_prova_rls_20261207_novas;
create table public.bkp_prova_rls_20261207_novas (tablename name, policyname name, cmd text, roles name[], qual text, with_check text);
alter table public.bkp_prova_rls_20261207_novas enable row level security;
insert into public.bkp_prova_rls_20261207_novas values
('orders','orders_insert_bloqueado','INSERT',array['authenticated']::name[],null,$e$false$e$),
('orders','orders_select','SELECT',array['authenticated']::name[],$e$(select is_admin())
    or ((select auth.uid()) = user_id)
    or exists (select 1 from public.drivers d
             where d.user_id = (select auth.uid())
               and ((d.id)::text = orders.assigned_driver_id or (d.user_id)::text = orders.assigned_driver_id
                 or (d.id)::text = orders.current_driver_offer_id or (d.user_id)::text = orders.current_driver_offer_id))
    or (restaurant_id in (select parceiro_minhas_lojas()))$e$,null),
('orders','orders_update','UPDATE',array['authenticated']::name[],$e$exists (select 1 from public.drivers d
             where d.user_id = (select auth.uid())
               and ((d.id)::text = orders.assigned_driver_id or (d.user_id)::text = orders.assigned_driver_id
                 or (d.id)::text = orders.current_driver_offer_id or (d.user_id)::text = orders.current_driver_offer_id))
    or ((select auth.uid()) = user_id) or (restaurant_id in (select parceiro_minhas_lojas()))$e$,$e$exists (select 1 from public.drivers d
             where d.user_id = (select auth.uid())
               and ((d.id)::text = orders.assigned_driver_id or (d.user_id)::text = orders.assigned_driver_id
                 or (d.id)::text = orders.current_driver_offer_id or (d.user_id)::text = orders.current_driver_offer_id))
    or ((select auth.uid()) = user_id) or (restaurant_id in (select parceiro_minhas_lojas()))$e$),
('orders','orders_update_anon','UPDATE',array['anon']::name[],$e$exists (select 1 from public.drivers d
             where d.user_id = (select auth.uid())
               and ((d.id)::text = orders.assigned_driver_id or (d.user_id)::text = orders.assigned_driver_id
                 or (d.id)::text = orders.current_driver_offer_id or (d.user_id)::text = orders.current_driver_offer_id))$e$,$e$exists (select 1 from public.drivers d
             where d.user_id = (select auth.uid())
               and ((d.id)::text = orders.assigned_driver_id or (d.user_id)::text = orders.assigned_driver_id
                 or (d.id)::text = orders.current_driver_offer_id or (d.user_id)::text = orders.current_driver_offer_id))$e$),
('products','products_delete','DELETE',array['authenticated']::name[],$e$is_admin() or ((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id))$e$,null),
('products','products_delete_anon','DELETE',array['anon']::name[],$e$((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id))$e$,null),
('products','products_insert','INSERT',array['authenticated']::name[],null,$e$((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id))
    or (equipa_pode(restaurant_id, 'menu'::text)
         or restaurant_id in (select restaurants.id from public.restaurants where restaurants.user_ = (select auth.uid()))
         or is_admin())$e$),
('products','products_insert_anon','INSERT',array['anon']::name[],null,$e$((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id))$e$),
('products','products_update','UPDATE',array['authenticated']::name[],$e$((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id))
    or (equipa_pode(restaurant_id, 'menu'::text)
         or restaurant_id in (select restaurants.id from public.restaurants where restaurants.user_ = (select auth.uid()))
         or is_admin())$e$,$e$((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id))
    or (equipa_pode(restaurant_id, 'menu'::text)
         or restaurant_id in (select restaurants.id from public.restaurants where restaurants.user_ = (select auth.uid()))
         or is_admin())$e$),
('products','products_update_anon','UPDATE',array['anon']::name[],$e$((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id))$e$,$e$((select auth.uid()) = (select restaurants.user_id from public.restaurants where restaurants.id = products.restaurant_id))$e$),
('restaurants','restaurants_insert','INSERT',array['authenticated']::name[],null,$e$(((select auth.jwt()) ->> 'role'::text) = 'service_role'::text) or is_admin()$e$),
('restaurants','restaurants_insert_anon','INSERT',array['anon']::name[],null,$e$(((select auth.jwt()) ->> 'role'::text) = 'service_role'::text)$e$),
('drivers','drivers_select','SELECT',array['authenticated']::name[],$e$is_admin() or (user_id = (select auth.uid()))$e$,null),
('drivers','drivers_select_anon','SELECT',array['anon']::name[],$e$is_admin()$e$,null),
('drivers','drivers_update','UPDATE',array['public']::name[],$e$is_admin() or (user_id = (select auth.uid()))$e$,$e$is_admin() or ((user_id = (select auth.uid()))
        and ((approval_status = 'pending'::text)
             or ((approval_status = 'approved'::text) and ((is_banned = false) or (is_banned is null)) and (deleted_at is null))))$e$),
('driver_transactions','driver_transactions_select','SELECT',array['authenticated']::name[],$e$(select is_admin()) or (driver_id = (select auth.uid()))$e$,null),
('driver_transactions','driver_transactions_select_anon','SELECT',array['anon']::name[],$e$(driver_id = (select auth.uid()))$e$,null);
drop table if exists public.bkp_prova_rls_20261207_apagadas;
create table public.bkp_prova_rls_20261207_apagadas (tablename name, policyname name);
alter table public.bkp_prova_rls_20261207_apagadas enable row level security;
insert into public.bkp_prova_rls_20261207_apagadas values
('orders','orders_insert_client'),
('orders','orders_insert_partner'),
('orders','orders_select_admin'),
('orders','orders_select_client'),
('orders','orders_select_driver'),
('orders','orders_select_partner'),
('orders','orders_update_client'),
('orders','orders_update_driver'),
('orders','orders_update_partner'),
('products','products_delete_admin'),
('products','products_delete_owner'),
('products','products_equipa_menu_insert'),
('products','products_insert_owner'),
('products','products_write_own_restaurant'),
('products','products_equipa_menu_update'),
('products','products_update_own_restaurant'),
('products','products_update_owner'),
('restaurants','restaurants_block_direct_insert'),
('restaurants','restaurants_insert_admin_only'),
('restaurants','restaurants_insert_service_role_only'),
('restaurants','restaurants_insert_via_edge_function_only'),
('drivers','admin_select_all_drivers'),
('drivers','drivers_select_own'),
('drivers','admin_update_all_drivers'),
('drivers','drivers_update_own'),
('driver_transactions','driver_transactions_select_admin'),
('driver_transactions','driver_transactions_self_read');

-- 2) Função de prova:
-- Prova do Bloco 2 — SÓ LEITURA, sem DDL e sem trancas (versão 2, 07/12/2026).
--
-- ⚠️ Lição: a 1.ª versão desta prova aplicava a migração dentro de uma transação desfeita. O DROP/CREATE
-- POLICY tranca as tabelas (AccessExclusiveLock) até ao fim da transação; com as contagens lentas e o
-- gateway do MCP a cair, a sessão ficou viva ~3,5 min a trancar orders/drivers/products (05:58–06:01 UTC),
-- até ser cancelada à mão. NUNCA provar regras de acesso com DDL em produção.
--
-- Como funciona agora: as regras novas (migração 20261207070000) estão em linhas da tabela
-- public.bkp_prova_rls_20261207_novas, e as que a migração apaga em public.bkp_prova_rls_20261207_apagadas.
-- Para cada conta e papel (cliente, estafeta Valdemir, parceiro = authenticated; anónimo = anon), para cada
-- tabela, comando (SELECT/UPDATE/DELETE/INSERT) e parte (using/check), conta as linhas que passam:
--   antes  = OR das regras PERMISSIVAS de produção que valem para o papel (pg_policies);
--   depois = o mesmo, mas trocando as apagadas pelas novas.
-- As regras RESTRITIVAS são iguais nos dois lados, por isso não entram. As expressões correm com a
-- identidade da conta (request.jwt.claims) e devem dar números iguais.
create or replace function public._prova_rls_20261207_v2(p_tabelas text) returns jsonb
language plpgsql as $prova$
declare
  contas jsonb := '[
    {"n":"cliente","uid":"4abf0e49-d44b-4356-9e17-9126f5988581","papel":"authenticated"},
    {"n":"valdemir","uid":"e355fde0-b634-48ba-bce1-e2a4466c4cc2","papel":"authenticated"},
    {"n":"parceiro","uid":"6d9a1fe4-1898-4197-9191-efff49d0e1db","papel":"authenticated"},
    {"n":"anonimo","uid":null,"papel":"anon"}]';
  c jsonb; r jsonb := '{}'; n bigint; fase text; tb text; v_cmd text; parte text; expr text; sqlq text;
begin
  set local statement_timeout = '50s';
  for c in select * from jsonb_array_elements(contas) loop
    perform set_config('request.jwt.claims', jsonb_build_object('sub', c->>'uid', 'role', c->>'papel')::text, true);
    perform set_config('request.jwt.claim.sub', coalesce(c->>'uid', ''), true);
    perform set_config('request.jwt.claim.role', c->>'papel', true);
    foreach tb in array string_to_array(p_tabelas, ',') loop
      foreach v_cmd in array array['SELECT','UPDATE','DELETE','INSERT'] loop
        foreach parte in array (case v_cmd when 'UPDATE' then array['using','check'] when 'INSERT' then array['check'] else array['using'] end) loop
          foreach fase in array array['antes','depois'] loop
            with regras as (
              select p.policyname, p.cmd, p.roles, p.qual, p.with_check
                from pg_policies p
               where p.schemaname = 'public' and p.tablename = tb and p.permissive = 'PERMISSIVE'
                 and (fase = 'antes' or p.policyname not in
                      (select a.policyname from public.bkp_prova_rls_20261207_apagadas a where a.tablename = tb))
              union all
              select x.policyname, x.cmd, x.roles, x.qual, x.with_check
                from public.bkp_prova_rls_20261207_novas x
               where fase = 'depois' and x.tablename = tb
            )
            select string_agg('(' || coalesce(case when parte = 'using' then qual else coalesce(with_check, qual) end, 'false') || ')', ' or ')
              into expr
              from regras
             where (regras.cmd = v_cmd or regras.cmd = 'ALL')
               and (regras.roles && array['public', c->>'papel']::name[]);
            -- is_admin() não depende da linha: (select is_admin()) dá o mesmo e corre uma vez.
            expr := replace(coalesce(expr, 'false'), 'is_admin()', '(select is_admin())');
            sqlq := case when tb = 'products'
              -- as regras permissivas de products só olham para restaurant_id: conta-se por loja (mesmo resultado)
              then format('select coalesce(sum(cnt),0) from (select restaurant_id, count(*) as cnt from public.products group by restaurant_id) products where %s', expr)
              else format('select count(*) from public.%I where %s', tb, expr) end;
            execute sqlq into n;
            r := jsonb_set(r, array[c->>'n' || ' | ' || lower(v_cmd) || ' ' || tb || ' (' || parte || ')'],
                   coalesce(r->(c->>'n' || ' | ' || lower(v_cmd) || ' ' || tb || ' (' || parte || ')'), '{}'::jsonb)
                   || jsonb_build_object(fase, n), true);
          end loop;
        end loop;
      end loop;
    end loop;
  end loop;
  return jsonb_build_object(
    'verificacoes', (select count(*) from jsonb_each(r)),
    'diferentes', coalesce((select jsonb_object_agg(key, value) from jsonb_each(r) where value->'antes' is distinct from value->'depois'), '{}'),
    'tudo', r);
end
$prova$;
revoke all on function public._prova_rls_20261207_v2(text) from public, anon, authenticated;
-- Correr: select public._prova_rls_20261207_v2('orders,drivers,driver_transactions,restaurants');
--         select public._prova_rls_20261207_v2('products');
