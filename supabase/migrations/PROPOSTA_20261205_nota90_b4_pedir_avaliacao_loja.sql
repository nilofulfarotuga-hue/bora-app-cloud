-- PROPOSTA — nota-90 · B4 (05/12/2026) — pedir a avaliação da loja de apps
-- Ainda NÃO aplicada. Quem aplica é o orquestrador da missão, depois de rever.
--
-- O QUE FAZ
--   1. Cria dois interruptores em platform_settings (categoria 'cliente'):
--        feature_pedir_avaliacao_loja = true   (liga/desliga o pedido)
--        pedir_avaliacao_loja_dias    = 90     (dias entre dois pedidos à mesma pessoa)
--   2. Cria a tabela public.pedidos_avaliacao_loja: uma linha por cada vez que a
--      app mostrou a alguém a caixa "avalie a app" da loja (quem, quando, em que
--      plataforma, a seguir a que pedido). RLS ligada: cada pessoa lê só as suas
--      linhas, o admin lê todas, ninguém escreve direto.
--   3. Cria duas funções para a app do cliente:
--        pedir_avaliacao_loja_estado()            -> { conta_demo, ultimo_pedido_em }
--        pedir_avaliacao_loja_registar(pedido, plataforma) -> grava a linha
--
-- PORQUÊ
--   As lojas de apps têm zero avaliações (análise paridade-nota-2026-12-05). A app
--   passa a pedir a avaliação a quem deu 5 estrelas a um pedido entregue, no
--   máximo uma vez a cada 90 dias POR PESSOA. A data fica no aparelho, mas só o
--   servidor sabe que a mesma pessoa já viu o pedido noutro telemóvel ou antes
--   de reinstalar a app; e só o servidor sabe ao certo quais são as contas de
--   demonstração (is_demo_user). Sem esta migração a app funciona na mesma, só
--   com a data do aparelho e os padrões de e-mail de demonstração.
--
-- NÃO MEXE em dinheiro, pedidos, estafetas, carteiras nem tokens. Só lê
-- public.orders (para confirmar que o pedido é da pessoa) e public.is_demo_user.
--
-- COMO SE REVERTE
--   Desligar sem apagar nada (basta isto para a app deixar de pedir): no painel
--   admin, Sistema e Configurações > Configurações > CLIENTE >
--   feature_pedir_avaliacao_loja > Desligado (fica registado em nome do admin).
--   Apagar tudo o que esta migração criou:
--     drop function if exists public.pedir_avaliacao_loja_registar(text, text);
--     drop function if exists public.pedir_avaliacao_loja_estado();
--     drop table if exists public.pedidos_avaliacao_loja;
--     delete from public.platform_settings
--      where key in ('feature_pedir_avaliacao_loja', 'pedir_avaliacao_loja_dias');
--   (a app aguenta a falta das funções: cai na data guardada no aparelho.)
--
-- Idempotente: pode correr duas vezes sem estragar nada.

begin;

-- 1) Interruptores. ON CONFLICT DO NOTHING: nunca desfaz uma escolha do admin.
--    As descrições aparecem no painel admin, por isso vão em português do Brasil.
insert into public.platform_settings (key, value, description, category) values
  ('feature_pedir_avaliacao_loja', 'true'::jsonb,
   'Pedir avaliação na loja de aplicativos (App Store / Google Play) a quem deu 5 estrelas a um pedido entregue. Aparece a caixinha do próprio celular, no máximo uma vez a cada X dias por pessoa (veja pedir_avaliacao_loja_dias). Nunca aparece no site nem em contas de demonstração. Não muda nenhum valor.',
   'cliente'),
  ('pedir_avaliacao_loja_dias', '90'::jsonb,
   'Quantos dias esperar antes de pedir de novo a avaliação na loja de aplicativos à mesma pessoa (90 = no máximo uma vez a cada 3 meses). Número inteiro entre 1 e 365.',
   'cliente')
on conflict (key) do nothing;

-- 2) Registo de cada pedido de avaliação mostrado.
create table if not exists public.pedidos_avaliacao_loja (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references auth.users (id) on delete cascade,
  order_id    text,
  plataforma  text not null check (plataforma in ('android', 'ios')),
  pedido_em   timestamptz not null default now()
);

comment on table public.pedidos_avaliacao_loja is
  'nota-90 B4: cada vez que a app mostrou a caixa de avaliação da loja de apps a um cliente (no máximo 1 a cada N dias). Só as funções pedir_avaliacao_loja_* escrevem aqui.';

create index if not exists pedidos_avaliacao_loja_user_quando_idx
  on public.pedidos_avaliacao_loja (user_id, pedido_em desc);

alter table public.pedidos_avaliacao_loja enable row level security;

-- Cada pessoa lê as suas linhas; o admin lê todas. Sem políticas de escrita:
-- só a função SECURITY DEFINER abaixo grava.
drop policy if exists pedidos_avaliacao_loja_select_proprio_ou_admin
  on public.pedidos_avaliacao_loja;
create policy pedidos_avaliacao_loja_select_proprio_ou_admin
  on public.pedidos_avaliacao_loja
  for select
  to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));

revoke all on table public.pedidos_avaliacao_loja from public, anon;
revoke insert, update, delete, truncate on table public.pedidos_avaliacao_loja from authenticated;
grant select on table public.pedidos_avaliacao_loja to authenticated;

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

commit;

-- CONFERIR DEPOIS DE APLICAR (só leitura):
--   select key, value, category from public.platform_settings
--    where key in ('feature_pedir_avaliacao_loja', 'pedir_avaliacao_loja_dias');
--   select relrowsecurity from pg_class where oid = 'public.pedidos_avaliacao_loja'::regclass;
--   select proname, proacl from pg_proc where proname like 'pedir_avaliacao_loja_%';
