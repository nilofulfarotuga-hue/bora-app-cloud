-- PROPOSTA-7 (03/12/2026, missão fechar-pendentes-2026-12-03, pedido de revisão #76). APLICA: a Claude.ai.
-- Mexe em dinheiro (devolução na Stripe): já autorizado pelo Danilo a 03/12 21:16 ("mais tempo").
--
-- Porquê: na ação 'devolver' a Edge cleaning-tempo-extra lia o pedido com
-- cleaning_tempo_extra_para_cobrar(p_id, <id do admin>), que só conhece o cliente e a profissional:
-- dava 'pedido_nao_encontrado' (404) e a devolução nunca chegava à Stripe.
-- Agora a Edge lê o pedido por esta função, que confere PRIMEIRO que quem pede é admin.
--
-- Sem DROP nem REVOKE: quem pode chamar limita-se com guarda dentro da função
-- (só a chave de serviço, ou seja a Edge; e o utilizador que a Edge validou tem de ser admin,
-- com a mesma regra do is_admin()). Só lê: não muda nada na tabela.

create or replace function public.cleaning_tempo_extra_para_devolver(p_id uuid, p_admin_user_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare v_t cleaning_tempo_extra;
begin
  -- só a Edge (chave de serviço): guarda no lugar das permissões
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  -- o admin primeiro (a mesma regra do is_admin(), para o utilizador que a Edge validou)
  if p_admin_user_id is null or not exists (
       select 1 from auth.users u
        where u.id = p_admin_user_id
          and (coalesce(u.raw_app_meta_data ->> 'role', '') = 'admin'
               or u.email in ('nilofulfarotuga@gmail.com', 'nilofulfaro@gmail.com'))) then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  select * into v_t from cleaning_tempo_extra where id = p_id;
  if v_t.id is null then raise exception 'pedido_nao_encontrado'; end if;
  return jsonb_build_object(
    'estado', v_t.estado, 'metodo', v_t.metodo, 'amount_cents', v_t.cents,
    'payment_intent_id', v_t.payment_intent_id, 'stripe_account', v_t.stripe_account,
    'stripe_refund_key', 'cleaning-tempo-extra-refund-' || v_t.id::text);
end $$;

-- PROVAS depois de aplicar (não mexem em nada):
--  1) select prosecdef from pg_proc where proname = 'cleaning_tempo_extra_para_devolver';           -- true
--  2) como utilizador normal (SQL editor com role authenticated): select public.cleaning_tempo_extra_para_devolver(gen_random_uuid(), gen_random_uuid());
--     → erro 'forbidden'
--  3) pela Edge publicada, com um id que não existe e o token de um admin → 404 pedido_nao_encontrado;
--     com o token de um cliente → 403 so_admin.
