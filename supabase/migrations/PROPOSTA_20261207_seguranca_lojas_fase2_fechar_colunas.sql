-- PROPOSTA — NÃO APLICAR AINDA. fecho-tudo-2026-12-07, BLOCO C (C1 + C2), FASE 2.
--
-- O quê: fecha por coluna o que é privado em `restaurants` e o preço de balcão
-- de `products` para os papéis da app (anon e authenticated). service_role e
-- postgres continuam a ler tudo (Edge Functions e funções SECURITY DEFINER não
-- mudam).
--   restaurants: anon lê 58 colunas públicas; authenticated lê essas + user_id,
--   user_ (as políticas de dono e os filtros .eq('user_id', uid) precisam).
--   Fechadas a ambos (23): phone, email, whatsapp, nif, iban, legal_name, birth_date, business_registration_number, owner_doc_url, activity_doc_url, mbway_phone, fcm_token, alert_call_phone, alert_call_webhook_url, stripe_account_id, stripe_account_status, stripe_charges_enabled, stripe_payouts_enabled, stripe_requirements, stripe_onboarded_at, stripe_account_owner, approved_by, rejection_reason.
--   products: anon e authenticated leem tudo menos partner_shelf_price e
--   shelf_price_per_kg.
-- O privado lê-se pelas funções guardadas da fase 1 (migração
-- 20261207213011): lojas_dados_privados, loja_telefone_do_pedido,
-- loja_vendedor_do_pedido, lojas_precos_balcao; e parceiro_loja_pelo_email
-- (20261207213749).
--
-- QUANDO aplicar (condição obrigatória):
--   A app antiga (versionCode <= o último publicado antes deste ramo; hoje há
--   aparelhos com 815) faz `select()` inteiro em restaurants na lista das
--   lojas (visitantes incluídos) e pede partner_shelf_price na projeção dos
--   produtos. Com esta migração ESSA app deixava de mostrar lojas.
--   1) Publicar a app com o código da fase 1 (ramo ai/2026-12-07-fecho-seguranca).
--      O primeiro versionCode Android com este código = N (o CI dá-o no merge;
--      é > 815). No iPhone o build é o correspondente da mesma publicação.
--   2) Subir platform_settings app_min_supported_version_code = N e
--      app_min_supported_version_code_ios = build iOS dessa publicação.
--   3) Esperar que *_push_tokens.app_build >= N na grande maioria dos aparelhos
--      ativos (30 dias). Os aparelhos com app_build NULL são apps antigas
--      (anteriores ao registo do build) — o passo 2 é que as obriga a atualizar.
--   4) Ver o bora-site (outro repo) e qualquer página pública que leia
--      restaurants/products com a chave anon: tem de listar colunas.
--   Só então aplicar.
--
-- Atenção ao futuro: com permissões por coluna, uma COLUNA NOVA em restaurants
-- ou products nasce SEM leitura para anon/authenticated. Toda a migração que
-- acrescente coluna legível pela app tem de fazer `grant select (col) ...`.
--
-- Prova depois de aplicar (deve dar f,f,t,t,f,t):
--   select has_column_privilege('anon','public.restaurants','nif','select'),
--          has_column_privilege('authenticated','public.restaurants','phone','select'),
--          has_column_privilege('anon','public.restaurants','name','select'),
--          has_column_privilege('authenticated','public.restaurants','user_id','select'),
--          has_column_privilege('authenticated','public.products','partner_shelf_price','select'),
--          has_column_privilege('anon','public.products','price','select');
-- Voltar atrás: grant select on public.restaurants, public.products to anon, authenticated;

begin;
set local lock_timeout = '5s';

revoke select on public.restaurants from anon, authenticated;
grant select (
  id, created_at, name, address, is_partner, category, cuisine_type,
  photo_url, is_online, lat, lng, reservations_enabled, business_hours,
  is_active_admin, approval_status, approved_at, avg_rating, ratings_count,
  takeaway_enabled, takeaway_default_prep_minutes, curbside_enabled,
  hero_image_url, submitted_at, reviewed_at, cover_url, extra_categories,
  coming_soon, coming_soon_text, partner_commission_billing, about_text,
  social_facebook, social_instagram, min_order_cents_override,
  small_order_fee_cents_override, gallery_urls, app_markup_pct,
  dsa_self_certified_at, dsa_self_cert_version, order_by_phone,
  phone_order_number, dispatch_delay_minutes, phone_prep_minutes, pausa_ate,
  free_delivery_min_cents, busy_extra_minutes, busy_until,
  produto_destaque_id, produto_destaque_rotulo, so_lista_permissao,
  pharmacy_prescription_mode, partner_extra_commission_pct,
  partner_extra_commission_starts_at, aberta_ao_publico_em, embalagem_cents,
  embalagem_escalao_cents, partner_lang, reservation_mode,
  relatorio_semanal_ligado
) on public.restaurants to anon, authenticated;
grant select (user_id, user_) on public.restaurants to authenticated;

revoke select on public.products from anon, authenticated;
grant select (
  id, created_at, restaurant_id, name, description, photo_url, is_available,
  price, category, unit, brand_low, price_low, brand_mid, price_mid,
  brand_premium, price_premium, source, last_updated, is_popular, is_on_sale,
  discount_price, image_source, needs_photo, updated_at, category_root,
  search_normalized, taxonomy_section, taxonomy_confidence, needs_review,
  name_original, name_es, taxonomy_section_backup, removal_reason,
  sort_order, allergens, requires_prescription, sold_by_weight, esgotado_ate,
  age_restricted, variable_weight, diet_tags, diet_tags_source, diet_tags_at,
  discount_starts_at, discount_ends_at, discount_created_by,
  discount_enabled, preco_kg, peso_medio_kg, deposit_units, deposit_review,
  deposit_origem, alergenios_preenchido_em, is_medicine, preco_provisorio,
  personalizavel, preco_balcao_real, preco_balcao_real_em,
  preco_balcao_real_fonte
) on public.products to anon, authenticated;

commit;
