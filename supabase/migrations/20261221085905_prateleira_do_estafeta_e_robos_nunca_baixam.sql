-- 21/12/2026. Danilo 09:56: "Sim, eu autorizo sim" (repor 827 preços + travão) e "o preço da prateleira tem que
-- ser o mesmo preço que o estafeta ver (...) o estafeta pagou mais caro, mais barato, ele tem que corrigir".
-- Dois preços nas lojas NÃO-parceiras: products.price (cliente, igual à plataforma, só sobe) e
-- products.preco_balcao_real (prateleira, só o estafeta vê, corrige para cima e para baixo; vazio = igual ao price).
set local lock_timeout = '5s';

-- 1. Travão: um robô nunca baixa o preço do cliente; e quando o sobe, a prateleira que o estafeta vê fica guardada.
create or replace function public.fn_products_robo_nao_baixa()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if coalesce(auth.role(), '') <> 'service_role' or new.restaurant_id::text ~ '^farmacia' then return new; end if;
  if exists (select 1 from restaurants r where r.id::text = new.restaurant_id::text and coalesce(r.is_partner, false)) then
    return new;
  end if;
  if new.price < old.price then
    new.price := old.price;
  elsif new.price > old.price
        and new.preco_balcao_real is null and old.preco_balcao_real is null
        and new.preco_balcao_real_em is not distinct from old.preco_balcao_real_em then
    -- subida que não veio do talão (o talão carimba preco_balcao_real_em): é preço de plataforma
    new.preco_balcao_real := old.price;
    new.preco_balcao_real_em := now();
  end if;
  return new;
end $$;
revoke all on function public.fn_products_robo_nao_baixa() from public, anon, authenticated;

drop trigger if exists trg_products_zzzz_robo_nao_baixa on public.products;
create trigger trg_products_zzzz_robo_nao_baixa before update of price on public.products
  for each row when (new.price is distinct from old.price) execute function public.fn_products_robo_nao_baixa();

-- 2. Quando é que o talão mais barato corrige a prateleira do estafeta (o cliente não muda).
create or replace function public._balcao_real_aceita(p_price numeric, p_real numeric, p_novo numeric, p_sim numeric)
returns boolean language sql immutable set search_path to 'public' as $$
  select coalesce(p_novo > 0 and (
    (p_sim >= 0.9 and p_novo / nullif(coalesce(p_real, p_price), 0) between 0.70 and 1.30)
    or (p_sim >= 0.4 and p_novo / nullif(coalesce(p_real, p_price), 0) between 0.85 and 1.15)), false)
$$;
revoke all on function public._balcao_real_aceita(numeric, numeric, numeric, numeric) from public, anon, authenticated;

do $mig$
declare v_def text; v_a text; v_b text;
begin
  v_def := pg_get_functiondef('public.catalog_price_update_from_receipt(uuid)'::regprocedure);
  v_a := 'ELSIF v_new_unit < v_expected AND COALESCE((v_m->>''sim'')::numeric, 0) >= 0.9 THEN';
  v_b := 'ELSIF v_bsim >= 0.9 THEN';
  if (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1
     or (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b) <> 1 then
    raise exception 'texto inesperado: nada mudado';
  end if;
  v_def := replace(v_def, v_a, 'ELSIF v_new_unit < v_expected AND public._balcao_real_aceita(v_prod.price::numeric, v_prod.preco_balcao_real, v_new_base, COALESCE((v_m->>''sim'')::numeric, 0)) THEN');
  v_def := replace(v_def, v_b, 'ELSIF public._balcao_real_aceita(v_prod.price::numeric, v_prod.preco_balcao_real, v_new_unit, v_bsim) THEN');
  execute v_def;
end $mig$;

-- 3. Robô do site do Auchan: parado (já estava sem poder mudar nada).
select cron.alter_job(21, active := false);
