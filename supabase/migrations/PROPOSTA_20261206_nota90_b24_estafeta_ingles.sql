-- nota-90 B24 (06/12/2026): app do estafeta em inglês.
-- PROPOSTA — não aplicada. Sem DROP e sem REVOKE de nada que já exista:
-- só acrescenta (coluna nova anulável, 2 funções novas, 1 interruptor).
-- Não mexe em nenhum valor cobrado ou pago, nem em despacho.
--
-- 1) Interruptor: nasce DESLIGADO. Liga-se no painel admin → Definições →
--    "feature_estafeta_ingles" (admin_update_setting).
insert into public.platform_settings (key, value, description, category) values
  ('feature_estafeta_ingles', 'false'::jsonb,
   'App do estafeta em inglês: linha "Idioma da app" (PT | EN) no separador Conta e escolha gravada na conta do estafeta (drivers.driver_lang). Desligado: a linha não aparece. Não muda nenhum preço.',
   'drivers')
on conflict (key) do nothing;

-- 2) Idioma escolhido pelo estafeta, por conta (igual a restaurants.partner_lang).
--    Anulável: null = nunca escolheu = português.
alter table public.drivers
  add column if not exists driver_lang text;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'drivers_driver_lang_check'
      and conrelid = 'public.drivers'::regclass
  ) then
    alter table public.drivers
      add constraint drivers_driver_lang_check
      check (driver_lang is null or driver_lang in ('pt', 'en'));
  end if;
end $$;

-- 3) O próprio estafeta grava a escolha (botão PT | EN do separador Conta).
--    Identidade: sempre por user_id (skill identidade-estafeta).
create or replace function public.driver_set_lang(p_lang text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_n int;
begin
  if auth.uid() is null then
    raise exception 'auth_required' using errcode = '42501';
  end if;
  if p_lang is null or p_lang not in ('pt', 'en') then
    raise exception 'idioma_invalido' using errcode = '22023';
  end if;
  update public.drivers set driver_lang = p_lang where user_id = auth.uid();
  get diagnostics v_n = row_count;
  return jsonb_build_object('success', v_n > 0, 'contas', v_n, 'lang', p_lang);
end $function$;

-- 4) O admin vê/muda o idioma de um entregador (ficha do entregador) e fica
--    registrado no admin_audit_log.
create or replace function public.admin_set_driver_lang(p_user_id uuid, p_lang text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_n int; v_antes text;
begin
  if not public.is_admin() then
    raise exception 'admin_only' using errcode = '42501';
  end if;
  if p_lang is null or p_lang not in ('pt', 'en') then
    raise exception 'idioma_invalido' using errcode = '22023';
  end if;
  select driver_lang into v_antes from public.drivers where user_id = p_user_id limit 1;
  update public.drivers set driver_lang = p_lang where user_id = p_user_id;
  get diagnostics v_n = row_count;
  insert into public.admin_audit_log (admin_id, action, entity_type, entity_id, details)
  values (auth.uid(), 'driver_set_lang', 'driver', p_user_id,
          jsonb_build_object('antes', v_antes, 'depois', p_lang, 'contas', v_n));
  return jsonb_build_object('success', v_n > 0, 'contas', v_n, 'lang', p_lang);
end $function$;

-- Permissões: ver PROPOSTA_20261206_nota90_b24_estafeta_ingles_parte2_permissoes.sql
-- (separado para esta parte nunca pedir confirmação no Supabase). Sem a
-- parte 2 as funções já recusam quem não tem sessão (auth_required /
-- admin_only).
