-- nota-90-2026-12-05, achado-42 (revisão da fase 1, Bloco 2): só o servidor escreve na pasta
-- `espelho/` do balde product-images, e o robô das fotos só troca o endereço de um produto para
-- um ficheiro que foi o servidor a guardar.
--
-- PORQUÊ: o caminho da cópia é previsível (espelho/<pasta>/<sha256 do endereço público da foto>)
-- e qualquer conta com sessão podia enviar ficheiros para qualquer pasta do balde. Quem enviasse
-- uma imagem sua para o caminho de uma foto ainda não copiada via o robô encontrá-la ("já
-- existia") e apontar os produtos para ela. Conferido a 05/12/2026 antes de aplicar: 0 ficheiros
-- de contas na pasta (25 387 ficheiros, todos sem dono = guardados pelo servidor).
--
-- O QUE MUDA
--  1. Enviar (INSERT) e mexer/mover (UPDATE) no balde continuam como estavam, menos na pasta
--     `espelho/`: aí só o servidor (service_role, que não passa por estas políticas).
--  2. espelho_fotos_trocar recusa o destino se o ficheiro não existir no balde ou tiver dono.
-- Não mexe em preços, pedidos nem dinheiro.
--
-- Reverter: repor as duas políticas sem a condição da pasta
--   alter policy product_images_partner_insert on storage.objects
--     with check (bucket_id = 'product-images');
--   alter policy product_images_owner_update on storage.objects
--     using (bucket_id = 'product-images' and auth.uid() = owner)
--     with check (bucket_id = 'product-images' and auth.uid() = owner);
--   e aplicar de novo espelho_fotos_trocar da migração 20261205114944.

alter policy product_images_partner_insert on storage.objects
  with check (bucket_id = 'product-images'
              and (storage.foldername(name))[1] is distinct from 'espelho');

alter policy product_images_owner_update on storage.objects
  using (bucket_id = 'product-images' and auth.uid() = owner)
  with check (bucket_id = 'product-images' and auth.uid() = owner
              and (storage.foldername(name))[1] is distinct from 'espelho');

create or replace function public.espelho_fotos_trocar(p_antiga text, p_nova text)
returns integer
language plpgsql security definer
set search_path to 'public'
as $fn$
declare
  v_nosso constant text := 'https://ojykpzwqrtusfeakzrna.supabase.co/';
  v_caminho text;
  v_n integer;
begin
  if p_nova is null or p_nova not like v_nosso || 'storage/v1/object/public/product-images/espelho/%' then
    raise exception 'destino_invalido' using errcode = '22023';
  end if;
  if p_antiga is null or p_antiga not like 'https://%' or p_antiga like v_nosso || '%'
     or not (public._espelho_host(p_antiga) = any (public._espelho_hosts())) then
    raise exception 'origem_invalida' using errcode = '22023';
  end if;

  -- achado-42: o ficheiro tem de existir e ter sido guardado pelo servidor (sem dono).
  v_caminho := substring(p_nova from '/product-images/(espelho/.+)$');
  if v_caminho is null or not exists (
       select 1 from storage.objects o
        where o.bucket_id = 'product-images' and o.name = v_caminho
          and o.owner is null and o.owner_id is null) then
    raise exception 'ficheiro_nao_e_nosso' using errcode = '22023';
  end if;

  insert into public.bkp_products_photo_url_20261205 (id, restaurant_id, photo_url)
  select p.id, p.restaurant_id, p.photo_url from public.products p where p.photo_url = p_antiga
  on conflict (id) do nothing;

  update public.products set photo_url = p_nova where photo_url = p_antiga;
  get diagnostics v_n = row_count;

  update public.espelho_fotos_falhas set resolvida_em = now() where url = p_antiga and resolvida_em is null;
  return v_n;
end;
$fn$;

revoke all on function public.espelho_fotos_trocar(text, text) from public, anon, authenticated;
