-- Missão fecho-tudo-2026-12-07 · BLOCO C (segurança) · FASE 1 — aplica-se já, não parte nada.
--
-- O problema (achado-seguranca-lojas da nota-90 e achado-10): o visitante sem conta (anon) e
-- qualquer conta (authenticated) leem TODAS as colunas de `restaurants` (NIF, IBAN, telefones,
-- email, token de notificação, conta Stripe, data de nascimento, documentos…) e
-- `products.partner_shelf_price` / `shelf_price_per_kg` (o que a loja recebe).
--
-- Porque é em 2 fases: a app publicada nas lojas lê `restaurants` com `select()` (= todas as
-- colunas) na lista de lojas, e o catálogo pede `partner_shelf_price`. Com permissões por coluna
-- essas leituras dão "permission denied" e a app antiga ficava sem lojas. Por isso:
--   FASE 1 (este ficheiro): tudo o que a app NOVA precisa para ler sem as colunas privadas
--     (funções guardadas) + o que já se pode fechar sem partir a app antiga.
--   FASE 2 (supabase/migrations/PROPOSTA_20261207_seguranca_lojas_fase2_fechar_colunas.sql):
--     REVOKE/GRANT por coluna, quando o build mínimo nos aparelhos for o desta missão.
--
-- O que este ficheiro faz:
--   1. order_driver_reimbursement: deixa de se poder chamar pela API (só service_role e as
--      funções do servidor que já a usam). O corpo fica igual (é dinheiro).
--   2. Políticas que leem `restaurants.user_`/`user_id` e estavam abertas a "public" passam a
--      "authenticated". Para o visitante já davam sempre falso (auth.uid() é nulo), por isso
--      nada muda hoje; na fase 2 evitam o "permission denied" ao visitante (as subconsultas das
--      políticas são verificadas com as permissões de quem lê).
--   3. Funções guardadas para ler o que é privado:
--        lojas_dados_privados(p_ids)      dono da loja ou admin
--        loja_telefone_do_pedido(p_order) cliente, estafeta, dono ou admin do pedido
--        loja_vendedor_do_pedido(p_order) idem (nome legal, NIF, morada para o recibo)
--        lojas_precos_balcao(p_loja, p_ids) dono da loja ou admin
--   4. loja_produto_json / loja_secao_pagina / descobrir_lista_do_mercado deixam de devolver
--      partner_shelf_price e shelf_price_per_kg (o cliente nunca os usou) e as duas últimas
--      deixam de passar a linha inteira de `products` (na fase 2 isso exigia todas as colunas).
--   5. Chave `admin_emails` (segredo) para a Edge notify-driver deixar de ter emails no código.

-- ── 1. order_driver_reimbursement ──────────────────────────────────────────────────────────
-- Quem a usa: _prestador_trabalhos, _talao_contas, _trg_alerta_pedido_no_vermelho_fn,
-- admin_order_cash_breakdown, apply_driver_cash_settlement, compute_driver_settlement,
-- post_order_to_ledger — todas SECURITY DEFINER do dono postgres (continuam a poder).
-- Nenhuma app, painel ou Edge a chama pela API. Não se pôs guarda com auth.uid() dentro do
-- corpo porque essas 7 funções (razão/ledger incluído) correm com o JWT de quem dispara o
-- gatilho: uma guarda devolvia 0/erro a meio de uma conta de dinheiro.
revoke execute on function public.order_driver_reimbursement(text) from public, anon, authenticated;
grant execute on function public.order_driver_reimbursement(text) to service_role;

-- ── 2. Políticas "public" que leem o dono da loja → só authenticated ───────────────────────
alter policy ratings_partner_owner_read on public.ratings to authenticated;
alter policy products_delete_owner on public.products to authenticated;
alter policy products_insert_owner on public.products to authenticated;
alter policy products_update_owner on public.products to authenticated;
alter policy credits_partner_read on public.restaurant_menu_credits to authenticated;
alter policy profiles_partner_full on public.client_restaurant_profiles to authenticated;
alter policy partner_manage_option_groups on public.product_option_groups to authenticated;
alter policy partner_manage_option_items on public.product_option_items to authenticated;

-- ── 3a. Dados privados da loja (dono ou admin) ─────────────────────────────────────────────
create or replace function public.lojas_dados_privados(p_ids text[] default null)
returns setof jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
           'id', r.id,
           'phone', r.phone, 'email', r.email, 'whatsapp', r.whatsapp,
           'nif', r.nif, 'iban', r.iban, 'legal_name', r.legal_name,
           'birth_date', r.birth_date,
           'business_registration_number', r.business_registration_number,
           'owner_doc_url', r.owner_doc_url, 'activity_doc_url', r.activity_doc_url,
           'mbway_phone', r.mbway_phone,
           'alert_call_phone', r.alert_call_phone,
           'stripe_account_status', r.stripe_account_status,
           'stripe_charges_enabled', r.stripe_charges_enabled,
           'stripe_payouts_enabled', r.stripe_payouts_enabled,
           'rejection_reason', r.rejection_reason,
           'user_id', r.user_id, 'user_', r.user_)
    from public.restaurants r
   where auth.uid() is not null
     and (public.is_admin() or r.user_id = auth.uid() or r.user_ = auth.uid())
     and (p_ids is null or r.id = any (p_ids));
$$;
comment on function public.lojas_dados_privados(text[]) is
  'fecho-tudo-2026-12-07 C1: colunas privadas de restaurants (telefone, email, NIF, IBAN, docs…) só para o dono da loja ou o admin. Sem p_ids: o dono recebe as suas lojas, o admin todas.';
revoke execute on function public.lojas_dados_privados(text[]) from public, anon;
grant execute on function public.lojas_dados_privados(text[]) to authenticated, service_role;

-- Quem participa num pedido (cliente, estafeta atribuído/ajudante, dono da loja, admin).
create or replace function public._participa_no_pedido(p_order_id text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select auth.uid() is not null and (
    public.is_admin()
    or exists (
      select 1
        from public.orders o
        left join public.restaurants r on r.id = o.restaurant_id
       where o.id = p_order_id
         and (
           o.user_id = auth.uid()
           or o.assigned_driver_id = auth.uid()::text
           or o.helper_driver_id = auth.uid()
           or o.driver_id = auth.uid()
           or exists (select 1 from public.drivers d
                       where d.user_id = auth.uid() and d.id::text = o.assigned_driver_id)
           or r.user_id = auth.uid()
           or r.user_ = auth.uid()
         )
    )
  );
$$;
revoke execute on function public._participa_no_pedido(text) from public, anon, authenticated;
grant execute on function public._participa_no_pedido(text) to service_role;

-- ── 3b. Telefone da loja PARCEIRA do pedido (estafeta e chat) ──────────────────────────────
create or replace function public.loja_telefone_do_pedido(p_order_id text)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(nullif(btrim(r.phone), ''), nullif(btrim(r.whatsapp), ''))
    from public.orders o
    join public.restaurants r on r.id = o.restaurant_id
   where o.id = p_order_id
     and coalesce(r.is_partner, false)
     and public._participa_no_pedido(p_order_id);
$$;
comment on function public.loja_telefone_do_pedido(text) is
  'fecho-tudo-2026-12-07 C1: telefone (senão WhatsApp) da loja parceira de um pedido, só para quem participa nele (cliente, estafeta, dono, admin).';
revoke execute on function public.loja_telefone_do_pedido(text) from public, anon;
grant execute on function public.loja_telefone_do_pedido(text) to authenticated, service_role;

-- ── 3c. Dados do vendedor para o recibo do pedido ──────────────────────────────────────────
create or replace function public.loja_vendedor_do_pedido(p_order_id text)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object('name', r.name, 'legal_name', r.legal_name,
                            'nif', r.nif, 'address', r.address)
    from public.orders o
    join public.restaurants r on r.id = o.restaurant_id
   where o.id = p_order_id
     and public._participa_no_pedido(p_order_id);
$$;
comment on function public.loja_vendedor_do_pedido(text) is
  'fecho-tudo-2026-12-07 C1: nome, nome legal, NIF e morada da loja de um pedido (cartão "Vendedor" do recibo), só para quem participa nele.';
revoke execute on function public.loja_vendedor_do_pedido(text) from public, anon;
grant execute on function public.loja_vendedor_do_pedido(text) to authenticated, service_role;

-- ── 3d. Preços de balcão (o que a loja recebe) — dono ou admin ─────────────────────────────
create or replace function public.lojas_precos_balcao(p_restaurant_id text, p_ids text[] default null)
returns table (id text, partner_shelf_price numeric, shelf_price_per_kg numeric)
language sql
stable
security definer
set search_path = public
as $$
  select p.id::text, p.partner_shelf_price, p.shelf_price_per_kg
    from public.products p
   where p.restaurant_id = p_restaurant_id
     and (p_ids is null or p.id = any (p_ids))
     and auth.uid() is not null
     and (public.is_admin() or exists (
           select 1 from public.restaurants r
            where r.id = p_restaurant_id
              and (r.user_id = auth.uid() or r.user_ = auth.uid())));
$$;
comment on function public.lojas_precos_balcao(text, text[]) is
  'fecho-tudo-2026-12-07 C2: partner_shelf_price e shelf_price_per_kg de uma loja, só para o dono ou o admin.';
revoke execute on function public.lojas_precos_balcao(text, text[]) from public, anon;
grant execute on function public.lojas_precos_balcao(text, text[]) to authenticated, service_role;

-- ── 4. Catálogo público sem preços de balcão ───────────────────────────────────────────────
create or replace function public.loja_produto_json(p products)
returns jsonb
language sql
stable
as $$
  select jsonb_build_object(
    'id', p.id, 'restaurant_id', p.restaurant_id, 'name', p.name,
    'description', p.description, 'price', p.price, 'price_low', p.price_low,
    'photo_url', p.photo_url,
    'is_available', p.is_available, 'category', p.category,
    'category_root', p.category_root, 'is_popular', p.is_popular,
    'is_on_sale', p.is_on_sale, 'discount_price', p.discount_price,
    'allergens', p.allergens, 'sold_by_weight', p.sold_by_weight,
    'diet_tags', p.diet_tags,
    'variable_weight', p.variable_weight, 'deposit_units', p.deposit_units,
    'sort_order', p.sort_order)
$$;

-- Igual ao de antes, mas com as colunas escritas (sem a linha inteira de products).
create or replace function public.loja_secao_pagina(p_restaurant_id text, p_chave text, p_depois_sort integer DEFAULT NULL::integer, p_depois_id text DEFAULT NULL::text, p_limite integer DEFAULT 60)
returns jsonb
language sql
stable
set search_path to 'public'
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', p.id, 'restaurant_id', p.restaurant_id, 'name', p.name,
           'description', p.description, 'price', p.price, 'price_low', p.price_low,
           'photo_url', p.photo_url,
           'is_available', p.is_available, 'category', p.category,
           'category_root', p.category_root, 'is_popular', p.is_popular,
           'is_on_sale', p.is_on_sale, 'discount_price', p.discount_price,
           'allergens', p.allergens, 'sold_by_weight', p.sold_by_weight,
           'diet_tags', p.diet_tags,
           'variable_weight', p.variable_weight, 'deposit_units', p.deposit_units,
           'sort_order', p.sort_order)
         order by p.sort_order nulls last, p.id), '[]'::jsonb)
    from products p
   where p.id in (
      select id from products
       where restaurant_id = p_restaurant_id
         and is_available = true
         and loja_chave_secao(category_root, category, name) = lower(p_chave)
         and (
           p_depois_id is null
           or (p_depois_sort is not null and (sort_order > p_depois_sort
                 or (sort_order = p_depois_sort and id > p_depois_id)
                 or sort_order is null))
           or (p_depois_sort is null and sort_order is null and id > p_depois_id)
         )
       order by sort_order nulls last, id
       limit greatest(1, least(coalesce(p_limite, 60), 200))
    )
$$;

create or replace function public.descobrir_lista_do_mercado(p_lista text, p_restaurant_id text, p_opcoes integer DEFAULT 5)
returns jsonb
language sql
stable
set search_path to 'public'
as $function$
  with entra as (
    select (auth.uid() is not null or session_user = 'postgres') as sim,
           coalesce((select (s.value #>> '{}') <> 'false' from public.platform_settings s
                      where s.key = 'feature_descobrir'), false) as ligado
  ),
  lista as (
    select l.slug, l.titulo, l.itens
      from public.listas_prontas l, entra
     where entra.sim and entra.ligado
       and l.slug = p_lista
       and l.ativa
  ),
  loja as (
    select r.id
      from public.restaurants r, entra
     where entra.sim
       and r.id = p_restaurant_id
       and r.approval_status = 'approved'
       and coalesce(r.is_active_admin, true)
       and not coalesce(r.coming_soon, false)
       and not coalesce(r.so_lista_permissao, false)
       and not public.is_demo_restaurant(r.id)
  ),
  itens as (
    select e.ord,
           btrim(coalesce(e.v ->> 'nome', '')) as nome,
           btrim(coalesce(nullif(btrim(coalesce(e.v ->> 'pesquisa', '')), ''), e.v ->> 'nome', '')) as pesquisa,
           public._descobrir_num(e.v, '{unidades}', 1, 1, 20)::int as unidades
      from lista, jsonb_array_elements(lista.itens) with ordinality as e(v, ord)
     where jsonb_typeof(e.v) = 'object'
  ),
  resolvidos as (
    select i.ord, i.nome, i.unidades,
           coalesce((
             select jsonb_agg(z.j order by z.score desc, z.name)
               from (
                 select jsonb_build_object(
                          'id', p.id, 'restaurant_id', p.restaurant_id, 'name', p.name,
                          'description', p.description, 'price', p.price, 'price_low', p.price_low,
                          'photo_url', p.photo_url,
                          'is_available', p.is_available, 'category', p.category,
                          'category_root', p.category_root, 'is_popular', p.is_popular,
                          'is_on_sale', p.is_on_sale, 'discount_price', p.discount_price,
                          'allergens', p.allergens, 'sold_by_weight', p.sold_by_weight,
                          'diet_tags', p.diet_tags,
                          'variable_weight', p.variable_weight, 'deposit_units', p.deposit_units,
                          'sort_order', p.sort_order) as j,
                        x.score, x.name
                   from public.pesquisa_produtos(i.pesquisa, lj.id, 24) x
                   join public.products p on p.id = x.id
                  where x.match_kind in ('exato', 'comeca', 'texto', 'sinonimo')
                    and p.is_available
                    and p.price > 0
                    and not coalesce(p.sold_by_weight, false)
                    and not coalesce(p.age_restricted, false)
                    and (p.esgotado_ate is null or p.esgotado_ate <= now())
                    and not exists (select 1 from public.product_option_groups g
                                     where g.product_id = p.id)
                  order by x.score desc, x.name
                  limit greatest(1, least(coalesce(p_opcoes, 5), 8))
               ) z), '[]'::jsonb) as opcoes
      from itens i
      cross join loja lj
     where i.nome <> ''
  )
  select case
    when not (select sim from entra) then
      jsonb_build_object('ok', false, 'erro', 'sem_sessao')
    when not (select ligado from entra) then
      jsonb_build_object('ok', false, 'erro', 'desligado')
    when not exists (select 1 from lista) then
      jsonb_build_object('ok', false, 'erro', 'lista_desconhecida')
    when not exists (select 1 from loja) then
      jsonb_build_object('ok', false, 'erro', 'mercado_indisponivel')
    else jsonb_build_object(
      'ok', true,
      'lista', (select slug from lista),
      'titulo', (select titulo from lista),
      'restaurant_id', (select id from loja),
      'itens', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'nome', r.nome, 'unidades', r.unidades, 'opcoes', r.opcoes)
               order by r.ord)
          from resolvidos r), '[]'::jsonb))
  end;
$function$;

-- ── 5. Emails de admin para as Edge (segredo; nunca no código nem no repo) ─────────────────
-- Os 2 emails que estavam escritos em notify-driver, lidos aqui pelo id da conta.
insert into public.platform_settings (key, value, description, category, is_secret)
select 'admin_emails',
       coalesce(jsonb_agg(lower(u.email) order by u.id), '[]'::jsonb),
       'Emails com poder de admin nas Edge Functions (notify-driver). Segredo: só admin e service_role leem. fecho-tudo-2026-12-07 C4.',
       'seguranca',
       true
  from auth.users u
 where u.id in ('503a2e09-2111-44b5-9852-d6d5897467f1', 'c9fccf85-03ee-4efc-83bf-613f211a78ff')
on conflict (key) do nothing;
