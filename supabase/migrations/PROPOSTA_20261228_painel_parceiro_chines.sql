-- PROPOSTA, por aplicar (28/12/2026): guardar o chinês na conta do parceiro.
-- Sem isto o chinês fica guardado só no aparelho. Só alarga o que já era aceite.
alter table public.restaurants drop constraint restaurants_partner_lang_chk;
alter table public.restaurants add constraint restaurants_partner_lang_chk
  check (partner_lang = any (array['pt'::text,'en'::text,'zh'::text]));
-- e em public.partner_set_lang(p_lang): aceitar também 'zh'.
