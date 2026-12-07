-- Missão app-leve-sem-fechar (03/12/2026), Bloco 4 — cópia de segurança antes de
-- trocar o photo_url das fotos do Continente pelo espelho no Storage.
-- Para voltar atrás: update products p set photo_url = b.photo_url
--   from bkp_products_photo_url_20261203 b where p.id = b.id;
create table if not exists public.bkp_products_photo_url_20261203 as
  select id, restaurant_id, photo_url, now() as copiado_em
    from public.products
   where photo_url like 'https://www.continente.pt/%';
alter table public.bkp_products_photo_url_20261203 enable row level security;
comment on table public.bkp_products_photo_url_20261203 is
  'Backup do photo_url dos produtos com foto em www.continente.pt antes de apontarem para o espelho no Storage (missão app-leve-sem-fechar 03/12/2026). Para voltar atrás: update products p set photo_url = b.photo_url from este backup b where p.id = b.id.';
