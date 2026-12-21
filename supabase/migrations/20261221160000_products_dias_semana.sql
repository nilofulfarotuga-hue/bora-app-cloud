-- Prato do dia (missão churrasqueira-mileu-2026-12-21, bloco 3).
-- products.dias_semana: os dias em que o produto se pede, 1 = segunda … 7 = domingo
-- (como DateTime.weekday no Dart). NULL ou vazio = todos os dias (o normal: nada muda
-- para os produtos que já existem). A app do cliente só mostra e só deixa pedir o
-- produto nos dias certos (hora de Lisboa); o dono edita no painel do parceiro e o
-- admin no painel admin. Não mexe em preços.
alter table public.products
  add column if not exists dias_semana smallint[];

alter table public.products
  drop constraint if exists products_dias_semana_validos;
alter table public.products
  add constraint products_dias_semana_validos
  check (dias_semana is null or dias_semana <@ array[1,2,3,4,5,6,7]::smallint[]);

comment on column public.products.dias_semana is
  'Prato do dia: dias em que o produto se pede (1=segunda..7=domingo). NULL/vazio = todos os dias. 21/12/2026.';

-- Painel admin (PT-BR): ler e gravar os dias de uma loja. Funções à parte para não
-- mexer no retorno de admin_list_products_by_partner_v2. Só admin (_admin_op_guard);
-- a gravação fica no admin_audit_log. Nascem fechadas a anon.
create or replace function public.admin_products_dias_semana(p_restaurant_id text)
returns table(id text, dias_semana smallint[])
language plpgsql stable security definer set search_path to 'public'
as $function$
declare
  v_admin record;
begin
  select admin_id, admin_email into v_admin from public._admin_op_guard();
  return query
  select p.id, p.dias_semana from public.products p
  where p.restaurant_id = p_restaurant_id and p.dias_semana is not null;
end;
$function$;

create or replace function public.admin_set_product_dias_semana(p_product_id text, p_dias smallint[])
returns jsonb
language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_admin record;
  v_old   record;
  v_novo  smallint[];
begin
  select admin_id, admin_email into v_admin from public._admin_op_guard();
  select coalesce(array_agg(distinct d order by d), '{}') into v_novo
    from unnest(coalesce(p_dias, '{}'::smallint[])) d;
  if not (v_novo <@ array[1,2,3,4,5,6,7]::smallint[]) then
    raise exception 'dias invalidos (1=segunda..7=domingo)';
  end if;
  if cardinality(v_novo) = 0 then v_novo := null; end if;

  select id, restaurant_id, name, dias_semana into v_old from public.products where id = p_product_id;
  if not found then raise exception 'product not found'; end if;
  if v_old.dias_semana is not distinct from v_novo then
    return jsonb_build_object('success', true, 'no_change', true);
  end if;

  update public.products set dias_semana = v_novo where id = p_product_id;

  insert into public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id_text, details)
  values (v_admin.admin_id, v_admin.admin_email, 'product_dias_semana_update', 'product', p_product_id,
    jsonb_build_object('product_name', v_old.name, 'restaurant_id', v_old.restaurant_id,
                       'old', v_old.dias_semana, 'new', v_novo));

  return jsonb_build_object('success', true, 'product_id', p_product_id, 'dias_semana', v_novo);
end;
$function$;

revoke all on function public.admin_products_dias_semana(text) from public, anon;
revoke all on function public.admin_set_product_dias_semana(text, smallint[]) from public, anon;
grant execute on function public.admin_products_dias_semana(text) to authenticated;
grant execute on function public.admin_set_product_dias_semana(text, smallint[]) to authenticated;
