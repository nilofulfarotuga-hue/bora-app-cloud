-- Missão estafeta-nao-se-engana (14/12/2026), bloco B5: código de barras que aprende sozinho.
-- Base para o futuro, DESLIGADA (estafeta_codigo_barras_ativo = false). Como a Instacart/Shipt/
-- Uber Eats: o estafeta lê o código do produto e a app avisa se não é o do pedido. Ainda não temos
-- códigos no catálogo, por isso aprendem-se: quando o mesmo EAN é visto 2 vezes num produto, em
-- pedidos cujo talão não teve alerta de tamanho, grava-se em products.ean.
-- Só ADD COLUMN, uma tabela nova com RLS, uma setting a false e uma RPC. Não mexe em preços.
-- APLICAR FORA das horas dos pedidos (AGENTS.md regra 15).

alter table public.products add column if not exists ean text;
create index if not exists idx_products_ean on public.products (ean) where ean is not null;

create table if not exists public.product_ean_vistos (
  id bigserial primary key,
  product_id text not null,
  ean text not null,
  order_id uuid,
  driver_id uuid,
  created_at timestamptz not null default now()
);
create index if not exists idx_product_ean_vistos_produto on public.product_ean_vistos (product_id, ean);
alter table public.product_ean_vistos enable row level security;
drop policy if exists product_ean_vistos_admin_le on public.product_ean_vistos;
create policy product_ean_vistos_admin_le on public.product_ean_vistos
  for select to authenticated using (public.is_admin());

insert into public.platform_settings (key, value, description, category)
values ('estafeta_codigo_barras_ativo', 'false'::jsonb,
        'Código de barras na lista de compras do estafeta (ler, aprender e avisar produto errado). Começa desligado.',
        'estafeta')
on conflict (key) do nothing;

-- A leitura de um código pelo estafeta do pedido. Devolve {ok, outro_produto, aprendido}.
create or replace function public.estafeta_ean_visto(p_order_id uuid, p_product_id text, p_ean text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  o record;
  v_ean text := regexp_replace(coalesce(p_ean, ''), '\s', '', 'g');
  v_outro text;
  v_vezes int;
  v_aprendido boolean := false;
begin
  if coalesce((select value from platform_settings where key = 'estafeta_codigo_barras_ativo'), 'false'::jsonb)
     <> 'true'::jsonb then
    return jsonb_build_object('ok', false, 'erro', 'desligado');
  end if;
  if v_ean !~ '^(\d{8}|\d{12,14})$' then
    return jsonb_build_object('ok', false, 'erro', 'ean_invalido');
  end if;
  select id, driver_id, assigned_driver_id, helper_driver_id, items into o from orders where id = p_order_id::text;
  if o.id is null then return jsonb_build_object('ok', false, 'erro', 'sem_pedido'); end if;
  if not (auth.uid() is not distinct from o.driver_id
          or auth.uid()::text is not distinct from o.assigned_driver_id
          or auth.uid() is not distinct from o.helper_driver_id) then
    raise exception 'sem acesso a este pedido';
  end if;
  if not exists (select 1 from jsonb_array_elements(coalesce(o.items, '[]'::jsonb)) it
                 where it->>'productId' = p_product_id) then
    return jsonb_build_object('ok', false, 'erro', 'produto_fora_do_pedido');
  end if;

  insert into product_ean_vistos (product_id, ean, order_id, driver_id)
  values (p_product_id, v_ean, p_order_id, auth.uid());

  select name into v_outro from products where ean = v_ean and id <> p_product_id limit 1;

  -- Aprender: 2 pedidos diferentes com talão sem alerta de tamanho.
  if v_outro is null and (select ean from products where id = p_product_id) is null then
    select count(distinct v.order_id) into v_vezes
      from product_ean_vistos v
      join order_receipts_v2 r on r.order_id = v.order_id::text
     where v.product_id = p_product_id and v.ean = v_ean
       and coalesce(jsonb_array_length(case when jsonb_typeof(r.receipt_parsed->'alertas_tamanho') = 'array'
                                            then r.receipt_parsed->'alertas_tamanho' end), 0) = 0;
    if v_vezes >= 2 then
      update products set ean = v_ean where id = p_product_id and ean is null;
      v_aprendido := found;
    end if;
  end if;

  return jsonb_build_object('ok', true, 'outro_produto', v_outro, 'aprendido', v_aprendido);
end $$;

revoke all on function public.estafeta_ean_visto(uuid, text, text) from public, anon;
grant execute on function public.estafeta_ean_visto(uuid, text, text) to authenticated, service_role;
