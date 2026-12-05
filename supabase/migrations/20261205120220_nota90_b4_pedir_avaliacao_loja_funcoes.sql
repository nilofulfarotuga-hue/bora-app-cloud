-- nota-90 · B4 (05/12/2026) — pedir a avaliação da loja de apps · parte 2 de 2: as duas funções
-- Aplicada em produção a 05/12/2026 pelo orquestrador da missão, depois de rever o SQL do ajudante.
--
-- O QUE FAZ
--   Cria duas funções para a app do cliente (fechadas a quem não tem sessão):
--     pedir_avaliacao_loja_estado()                     -> { conta_demo, ultimo_pedido_em }
--     pedir_avaliacao_loja_registar(pedido, plataforma) -> grava a linha
--   A data do último pedido fica no aparelho, mas só o servidor sabe que a mesma
--   pessoa já viu o pedido noutro telemóvel ou antes de reinstalar a app; e só o
--   servidor sabe ao certo quais são as contas de demonstração (is_demo_user).
--
-- NÃO MEXE em dinheiro. Só LÊ public.orders (para confirmar que o pedido é da
-- pessoa) e public.is_demo_user; a única escrita é na tabela pedidos_avaliacao_loja.
--
-- Como se reverte: ver a parte 1.

-- 3a) O que o servidor sabe de quem está a perguntar.
create or replace function public.pedir_avaliacao_loja_estado()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  v_uid    uuid := auth.uid();
  v_ultimo timestamptz;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '42501';
  end if;

  select max(p.pedido_em) into v_ultimo
    from public.pedidos_avaliacao_loja p
   where p.user_id = v_uid;

  return jsonb_build_object(
    'conta_demo',       public.is_demo_user(v_uid),
    'ultimo_pedido_em', v_ultimo
  );
end;
$function$;

revoke all on function public.pedir_avaliacao_loja_estado() from public, anon;
grant execute on function public.pedir_avaliacao_loja_estado() to authenticated;

-- 3b) Gravar que a caixa foi mostrada agora.
create or replace function public.pedir_avaliacao_loja_registar(
  p_order_id   text,
  p_plataforma text
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid        uuid := auth.uid();
  v_plataforma text := lower(coalesce(p_plataforma, ''));
  v_order_id   text;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '42501';
  end if;
  if v_plataforma not in ('android', 'ios') then
    raise exception 'PLATAFORMA_INVALIDA: %', coalesce(p_plataforma, '(vazio)');
  end if;

  -- Dois toques seguidos (ou uma app antiga a repetir) não fazem duas linhas.
  if exists (
    select 1
      from public.pedidos_avaliacao_loja p
     where p.user_id = v_uid
       and p.pedido_em > now() - interval '1 day'
  ) then
    return jsonb_build_object('ok', true, 'repetido', true);
  end if;

  -- Só se guarda o pedido se for mesmo desta pessoa (leitura, nada se altera).
  select o.id into v_order_id
    from public.orders o
   where o.id = p_order_id
     and o.user_id = v_uid;

  insert into public.pedidos_avaliacao_loja (user_id, order_id, plataforma)
  values (v_uid, v_order_id, v_plataforma);

  return jsonb_build_object('ok', true, 'repetido', false);
end;
$function$;

revoke all on function public.pedir_avaliacao_loja_registar(text, text) from public, anon;
grant execute on function public.pedir_avaliacao_loja_registar(text, text) to authenticated;
