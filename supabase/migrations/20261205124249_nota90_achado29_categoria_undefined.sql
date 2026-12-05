-- Missão nota-90-2026-12-05, achado-29.
-- Dois produtos disponíveis sem categoria a sério: um do Continente gravado com o texto
-- "undefined" (criava uma secção "Undefined" na loja) e um do Auchan sem categoria.
-- Ficam com a categoria dos irmãos (mesmo artigo, outro tamanho/variedade).
-- Cópia de segurança antes de mexer. Não toca em preços.

create table if not exists public.bkp_products_category_20261205 as
select id, restaurant_id, category, category_root, taxonomy_section, now() as copiado_em
from public.products
where id in ('cnt-6986671', 'auc-3438719');

alter table public.bkp_products_category_20261205 enable row level security;
revoke all on public.bkp_products_category_20261205 from public, anon, authenticated;

update public.products
set category = 'Casa e Jardim/Bazarão', category_root = 'Casa e Jardim'
where id = 'cnt-6986671' and category = 'undefined';

update public.products
set category = 'Fruta / Melão, Meloa E Melancia', category_root = 'Fruta'
where id = 'auc-3438719' and category is null;
