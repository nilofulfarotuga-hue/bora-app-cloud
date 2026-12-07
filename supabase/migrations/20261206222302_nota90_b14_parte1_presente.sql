-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b14_parte1_presente.sql (texto igual ao de produção).
-- PROPOSTA — nota-90-2026-12-05 · bloco B14 · Presente e cartão-presente
-- VERSÃO SEM APAGAR NADA (06/12/2026, ordem da Claude.ai das 21:15) · PARTE 1 de 4: definições e "enviar como presente"
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO (parte B, cartão-presente). NÃO APLICADA.
-- Autorização: Danilo, 05/12/2026 10:02, "Eu autorizo fazer o que mexe com o
-- dinheiro aí", só com os valores do bloco (10, 20, 50 € ou valor livre entre
-- 5 € e 150 €; validade 24 meses). Interruptores nascem DESLIGADOS.
--
-- ESTA PARTE
--   Definições do bloco (os dois interruptores nascem DESLIGADOS), as 4 leituras
--   de definições, a tabela pedido_presentes (com RLS) e as funções do presente.
--   NÃO mexe em dinheiro.
--
-- PORQUÊ ESTA VERSÃO
--   A ronda das 20:25 (e2e_log 24304) não conseguiu aplicar a versão de 05/12: o
--   Supabase pediu confirmação humana porque ela apagava e recriava a função oficial
--   da carteira (mudava-lhe a assinatura) e a restrição dos tipos da carteira. Esta
--   versão não apaga nada: nenhuma função, gatilho, tabela, política, índice, coluna ou
--   restrição que já exista é apagada ou trocada; não se tira permissão a nada que já
--   exista (só se fecham as funções e tabelas NOVAS, que nascem abertas no Supabase).
--   A função oficial da carteira fica igual; o cartão credita por uma função NOVA,
--   public.wallet_credit_gift_card (parte 2).
--   Idempotente: cada parte pode correr duas vezes sem mudar nada.
--
-- ORDEM DE APLICAÇÃO (impressões digitais em
--   docs/propostas/nota-90-2026-12-05/b14-b15-*/PARTES.md)
--   1. PROPOSTA_20261206_nota90_b14_parte1_presente.sql
--   2. PROPOSTA_20261206_nota90_b14_parte2_cartao_tabelas_carteira.sql
--   3. PROPOSTA_20261206_nota90_b14_parte3_cartao_funcoes.sql
--   4. PROPOSTA_20261206_nota90_b14_parte4_crons.sql
--   Depois: deploy das Edge cartao-presente-pagamento e cartao-presente-confirmar
--   (não mudaram: nunca chamaram a carteira), prova em rollback
--   (b14-b15-*/PROVA_EM_ROLLBACK_b14.sql) e só então ligar os interruptores.
--
-- NÃO TOCA
--   orders (só lê), drivers (só lê), ledger_entries, bora_tokens, payouts,
--   post_order_to_ledger, apply_order_financial_split, _create_order_core,
--   quote_order_pricing, finalizePurchase, stripe-webhook, wallet_credit_generic,
--   wallet_transactions_kind_check. Nenhum preço, taxa, comissão ou ganho muda.
--
-- COMO SE REVERTE
--   Desligar já, sem migração:
--     select public.admin_update_setting('feature_cartao_presente', 'false'::jsonb);
--     select public.admin_update_setting('feature_enviar_presente', 'false'::jsonb);
--   Desfazer o esquema: b14-b15-*/REVERTER_b14.sql (recusa correr com cartões
--   pagos por resgatar; as linhas já creditadas na carteira ficam sempre).

-- ════════════════════════════════════════════════════════════════════════════
-- 0. Definições (platform_settings). Os dois interruptores nascem DESLIGADOS.
-- ════════════════════════════════════════════════════════════════════════════
insert into public.platform_settings (key, value, description, category) values
  ('feature_enviar_presente', 'false'::jsonb,
   'Enviar um pedido como presente: nome, telemóvel e mensagem de quem recebe, e link público de seguimento (nota-90 B14). Não mexe em preços.',
   'cliente'),
  ('presente_apagar_dias', '7'::jsonb,
   'Presente: dias depois de o pedido acabar em que o nome, o telemóvel e a mensagem de quem recebeu são apagados (RGPD).',
   'cliente'),
  ('presente_link_base_url', to_jsonb('https://app.boraguarda.com/presente.html?c='::text),
   'Presente: princípio do link público de seguimento (o código vai colado no fim).',
   'cliente'),
  ('feature_cartao_presente', 'false'::jsonb,
   'Cartão-presente Bora: comprar, partilhar por link e resgatar para a Carteira Bora (nota-90 B14). DINHEIRO: só ligar depois da prova real.',
   'cliente'),
  ('cartao_presente_valores_cents', '[1000, 2000, 5000]'::jsonb,
   'Cartão-presente: valores sugeridos, em cêntimos (10, 20 e 50 €).',
   'cliente'),
  ('cartao_presente_min_cents', '500'::jsonb,
   'Cartão-presente: valor livre mínimo, em cêntimos (5 €).',
   'cliente'),
  ('cartao_presente_max_cents', '15000'::jsonb,
   'Cartão-presente: valor livre máximo, em cêntimos (150 €).',
   'cliente'),
  ('cartao_presente_validade_meses', '24'::jsonb,
   'Cartão-presente: meses de validade, a contar do pagamento. Vale para os cartões pagos depois da mudança.',
   'cliente'),
  ('cartao_presente_compras_dia', '3'::jsonb,
   'Cartão-presente: máximo de cartões que uma conta pode comprar em 24 horas (antifraude).',
   'cliente'),
  ('cartao_presente_teto_dia_cents', '50000'::jsonb,
   'Cartão-presente: teto de vendas de TODAS as contas juntas em 24 horas, em cêntimos (500 €). Atingido, a venda pára até ao dia seguinte.',
   'cliente'),
  ('cartao_presente_tentativas_hora', '5'::jsonb,
   'Cartão-presente: códigos errados que uma conta pode tentar numa hora antes de ficar bloqueada.',
   'cliente'),
  ('cartao_presente_resgate_proprio', 'true'::jsonb,
   'Cartão-presente: quem comprou pode resgatar o próprio cartão (como na Uber e na Glovo).',
   'cliente'),
  ('cartao_presente_link_base_url', to_jsonb('https://app.boraguarda.com/#/cartao/'::text),
   'Cartão-presente: princípio do link de resgate (o código vai colado no fim).',
   'cliente')
on conflict (key) do nothing;

-- Leitura segura de uma definição inteira / booleana (valor estragado = recurso, com aviso no log).
create or replace function public._b14_cfg_int(p_key text, p_recurso integer)
returns integer
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_txt text;
begin
  select value #>> '{}' into v_txt from public.platform_settings where key = p_key;
  if v_txt is null or btrim(v_txt) = '' then
    return p_recurso;
  end if;
  if btrim(v_txt) !~ '^-?[0-9]{1,9}$' then
    raise warning '_b14_cfg_int: % tem um valor que não é número inteiro (%): vale o recurso %', p_key, v_txt, p_recurso;
    return p_recurso;
  end if;
  return btrim(v_txt)::integer;
end;
$$;
revoke all on function public._b14_cfg_int(text, integer) from public, anon, authenticated;

create or replace function public._b14_cfg_bool(p_key text, p_recurso boolean)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $$
  select coalesce(
    (select case lower(btrim(value #>> '{}'))
              when 'true' then true
              when 'false' then false
            end
       from public.platform_settings where key = p_key),
    p_recurso);
$$;
revoke all on function public._b14_cfg_bool(text, boolean) from public, anon, authenticated;

create or replace function public._b14_cfg_txt(p_key text, p_recurso text)
returns text
language sql
stable
security definer
set search_path to 'public'
as $$
  select coalesce(
    (select nullif(btrim(value #>> '{}'), '') from public.platform_settings where key = p_key),
    p_recurso);
$$;
revoke all on function public._b14_cfg_txt(text, text) from public, anon, authenticated;

-- Primeiro nome, sem apelidos (o que pode ir a uma página pública).
create or replace function public._b14_primeiro_nome(p_nome text)
returns text
language sql
immutable
set search_path to 'public'
as $$
  select nullif(split_part(btrim(coalesce(p_nome, '')), ' ', 1), '');
$$;
revoke all on function public._b14_primeiro_nome(text) from public, anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- A. ENVIAR COMO PRESENTE
-- ════════════════════════════════════════════════════════════════════════════
create table if not exists public.pedido_presentes (
  order_id              text primary key references public.orders (id) on delete cascade,
  comprador_id          uuid not null references auth.users (id) on delete cascade,
  nome_destinatario     text,
  telefone_destinatario text,
  mensagem              text,
  codigo                text not null unique,
  criado_em             timestamptz not null default now(),
  atualizado_em         timestamptz not null default now(),
  dados_apagados_em     timestamptz,
  apagado_por           text check (apagado_por is null or apagado_por in ('cron', 'admin')),
  constraint pedido_presentes_codigo_comprido check (length(codigo) >= 48),
  constraint pedido_presentes_mensagem_curta check (mensagem is null or length(mensagem) <= 200)
);
comment on table public.pedido_presentes is
  'nota-90 B14: dados de quem recebe um pedido enviado como presente. O telemóvel serve só para esta entrega e é apagado presente_apagar_dias depois de o pedido acabar (RGPD).';
create index if not exists pedido_presentes_comprador_idx on public.pedido_presentes (comprador_id);
create index if not exists pedido_presentes_por_apagar_idx on public.pedido_presentes (criado_em)
  where dados_apagados_em is null;

alter table public.pedido_presentes enable row level security;
-- Em produção as tabelas novas nascem com TODOS os privilégios para anon e
-- authenticated (privilégios por omissão do esquema public): tira-se tudo e
-- fica só a leitura, que as políticas filtram.
revoke all on public.pedido_presentes from public, anon, authenticated;
grant select on public.pedido_presentes to authenticated;

do $pol$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'pedido_presentes' and policyname = 'pedido_presentes_le_comprador') then
    create policy pedido_presentes_le_comprador on public.pedido_presentes
      for select to authenticated
      using (comprador_id = auth.uid());
  end if;
end $pol$;

do $pol$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'pedido_presentes' and policyname = 'pedido_presentes_le_admin') then
    create policy pedido_presentes_le_admin on public.pedido_presentes
      for select to authenticated
      using (public.is_admin());
  end if;
end $pol$;
-- Sem políticas de insert/update/delete: só as funções deste ficheiro escrevem.
-- O estafeta NÃO lê a tabela: lê por presente_para_estafeta, só o pedido que
-- tem em curso.

-- Telemóvel: 9 dígitos de telemóvel português (com ou sem +351) ou um número
-- internacional completo começado por +. Devolve em formato +NNN…, ou null.
create or replace function public._presente_telefone(p_telefone text)
returns text
language plpgsql
immutable
set search_path to 'public'
as $$
declare
  v text := regexp_replace(coalesce(p_telefone, ''), '[^0-9+]', '', 'g');
begin
  if v ~ '^00[1-9][0-9]{7,14}$' then
    v := '+' || substr(v, 3);
  end if;
  if v ~ '^9[0-9]{8}$' then
    return '+351' || v;
  end if;
  if v ~ '^3519[0-9]{8}$' then
    return '+' || v;
  end if;
  if v ~ '^\+[1-9][0-9]{7,14}$' then
    return v;
  end if;
  return null;
end;
$$;
revoke all on function public._presente_telefone(text) from public, anon, authenticated;

-- O comprador grava (ou corrige) os dados do presente, logo a seguir à criação do pedido.
create or replace function public.presente_gravar(
  p_order_id text,
  p_nome     text,
  p_telefone text,
  p_mensagem text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_uid  uuid := auth.uid();
  v_o    record;
  v_nome text := regexp_replace(btrim(coalesce(p_nome, '')), '\s+', ' ', 'g');
  v_tel  text := public._presente_telefone(p_telefone);
  v_msg  text := nullif(btrim(coalesce(p_mensagem, '')), '');
  v_cod  text;
  v_apagado timestamptz;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'erro', 'sem_sessao');
  end if;
  if not public._b14_cfg_bool('feature_enviar_presente', false) then
    return jsonb_build_object('ok', false, 'erro', 'desligado');
  end if;
  if length(v_nome) < 2 or length(v_nome) > 60 then
    return jsonb_build_object('ok', false, 'erro', 'nome_invalido');
  end if;
  if v_tel is null then
    return jsonb_build_object('ok', false, 'erro', 'telefone_invalido');
  end if;
  if v_msg is not null and length(v_msg) > 200 then
    return jsonb_build_object('ok', false, 'erro', 'mensagem_longa');
  end if;

  select o.id, o.user_id, o.status, o.service_type
    into v_o
    from public.orders o
   where o.id = p_order_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'pedido_nao_encontrado');
  end if;
  if v_o.user_id is distinct from v_uid then
    return jsonb_build_object('ok', false, 'erro', 'pedido_de_outra_conta');
  end if;
  if v_o.status in ('delivered', 'cancelled', 'rejected') then
    return jsonb_build_object('ok', false, 'erro', 'pedido_terminado');
  end if;
  -- Só pedidos com entrega e PIN (restaurante e compras em loja).
  if coalesce(v_o.service_type, '') not in ('restaurant', 'storeShopping') then
    return jsonb_build_object('ok', false, 'erro', 'nao_aplica');
  end if;

  insert into public.pedido_presentes
    (order_id, comprador_id, nome_destinatario, telefone_destinatario, mensagem, codigo)
  values
    (p_order_id, v_uid, v_nome, v_tel, v_msg,
     replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''))
  on conflict (order_id) do update
     set nome_destinatario     = excluded.nome_destinatario,
         telefone_destinatario = excluded.telefone_destinatario,
         mensagem              = excluded.mensagem,
         atualizado_em         = now()
   where public.pedido_presentes.comprador_id = v_uid
     and public.pedido_presentes.dados_apagados_em is null
  returning codigo, dados_apagados_em into v_cod, v_apagado;

  if v_cod is null then
    return jsonb_build_object('ok', false, 'erro', 'dados_ja_apagados');
  end if;

  return jsonb_build_object(
    'ok', true,
    'order_id', p_order_id,
    'url', public._b14_cfg_txt('presente_link_base_url', 'https://app.boraguarda.com/presente.html?c=') || v_cod);
end;
$$;
revoke all on function public.presente_gravar(text, text, text, text) from public, anon;
grant execute on function public.presente_gravar(text, text, text, text) to authenticated;

-- O comprador volta a ler o presente do seu pedido (para o ecrã de seguimento e o botão de partilhar).
create or replace function public.presente_meu(p_order_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_uid uuid := auth.uid();
  v_p   public.pedido_presentes%rowtype;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'erro', 'sem_sessao');
  end if;
  select * into v_p from public.pedido_presentes
   where order_id = p_order_id and comprador_id = v_uid;
  if not found then
    return jsonb_build_object('ok', true, 'existe', false);
  end if;
  return jsonb_build_object(
    'ok', true,
    'existe', true,
    'apagado', v_p.dados_apagados_em is not null,
    'nome', v_p.nome_destinatario,
    'telefone', v_p.telefone_destinatario,
    'mensagem', v_p.mensagem,
    'url', case when v_p.dados_apagados_em is null
                then public._b14_cfg_txt('presente_link_base_url', 'https://app.boraguarda.com/presente.html?c=') || v_p.codigo
           end);
end;
$$;
revoke all on function public.presente_meu(text) from public, anon;
grant execute on function public.presente_meu(text) to authenticated;

-- A página pública. Aberta a anónimos DE PROPÓSITO: quem recebe o presente não
-- tem conta nem app. A chave é o código de 64 caracteres ao acaso (não se
-- adivinha). Só saem: estado, hora prevista, nome da loja, a mensagem, os
-- primeiros nomes e o PIN de entrega. Nunca morada, preço, telemóvel ou apelidos.
create or replace function public.presente_ver(p_codigo text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_p     public.pedido_presentes%rowtype;
  v_o     record;
  v_de    text;
  v_fase  text;
  v_texto text;
  v_fim   boolean;
  v_hex   text;
  v_pin   text;
  v_eta   integer;
  v_hora  text;
  v_dia   text;
begin
  if p_codigo is null or length(p_codigo) < 48 then
    return jsonb_build_object('ok', false, 'motivo', 'invalido');
  end if;
  select * into v_p from public.pedido_presentes where codigo = p_codigo;
  if not found then
    return jsonb_build_object('ok', false, 'motivo', 'invalido');
  end if;
  if v_p.dados_apagados_em is not null then
    return jsonb_build_object('ok', false, 'motivo', 'expirado');
  end if;

  select o.id, o.status, o.vendor_name, o.customer_name, o.scheduled_for, o.user_id
    into v_o
    from public.orders o
   where o.id = v_p.order_id;
  if not found then
    return jsonb_build_object('ok', false, 'motivo', 'invalido');
  end if;

  v_de := coalesce(
    public._b14_primeiro_nome(v_o.customer_name),
    (select public._b14_primeiro_nome(u.name) from public.users u where u.id = v_o.user_id));

  v_fim := v_o.status in ('delivered', 'cancelled', 'rejected');
  if v_o.status = 'delivered' then
    v_fase := 'entregue';   v_texto := 'O teu presente foi entregue.';
  elsif v_o.status in ('cancelled', 'rejected') then
    v_fase := 'cancelado';  v_texto := 'Este pedido foi cancelado.';
  elsif v_o.status in ('pickedUp', 'onTheWay') then
    v_fase := 'a_caminho';  v_texto := 'O teu presente vai a caminho.';
  elsif v_o.status = 'driverAccepted' then
    v_fase := 'a_recolher'; v_texto := 'O estafeta vai buscar o teu presente.';
  elsif v_o.scheduled_for is not null and v_o.scheduled_for > now() then
    v_fase := 'agendado';   v_texto := 'A entrega do teu presente está agendada.';
  else
    v_fase := 'a_preparar'; v_texto := 'A loja está a preparar o teu presente.';
  end if;

  if not v_fim then
    -- O MESMO PIN que driver_validate_delivery_pin espera: 4 primeiros hex do id.
    v_hex := substr(replace(v_o.id, '-', ''), 1, 4);
    if v_hex ~ '^[0-9a-fA-F]{4}$' then
      v_pin := ((('x' || lpad(v_hex, 8, '0'))::bit(32)::bigint % 9000) + 1000)::text;
    end if;
    if v_o.scheduled_for is not null and v_o.scheduled_for > now() then
      v_hora := to_char(v_o.scheduled_for at time zone 'Europe/Lisbon', 'HH24:MI');
      v_dia  := to_char(v_o.scheduled_for at time zone 'Europe/Lisbon', 'DD/MM');
    else
      v_eta := public._agent_eta_min(v_o.id);
      if v_eta is not null then
        v_hora := to_char((now() + make_interval(mins => v_eta)) at time zone 'Europe/Lisbon', 'HH24:MI');
      end if;
    end if;
  end if;

  return jsonb_build_object(
    'ok', true,
    'fase', v_fase,
    'estado_texto', v_texto,
    'terminado', v_fim,
    'loja', nullif(btrim(coalesce(v_o.vendor_name, '')), ''),
    'de', v_de,
    'para', public._b14_primeiro_nome(v_p.nome_destinatario),
    'mensagem', v_p.mensagem,
    'pin', v_pin,
    'hora_prevista', v_hora,
    'dia_previsto', v_dia,
    'atualizado_em', to_char(now() at time zone 'Europe/Lisbon', 'HH24:MI'));
end;
$$;
revoke all on function public.presente_ver(text) from public;
-- Motivo do acesso anónimo: página pública web/presente.html, aberta por quem não tem conta.
grant execute on function public.presente_ver(text) to anon, authenticated;

-- O estafeta do pedido, enquanto o tem em curso, lê o nome e o telemóvel de quem recebe.
create or replace function public.presente_para_estafeta(p_order_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_uid uuid := auth.uid();
  v_o   record;
  v_p   public.pedido_presentes%rowtype;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'erro', 'sem_sessao');
  end if;
  select o.id, o.status, o.assigned_driver_id into v_o
    from public.orders o where o.id = p_order_id;
  if not found
     or v_o.status not in ('driverAccepted', 'pickedUp', 'onTheWay')
     or not public._estafeta_atribuido(v_o.assigned_driver_id, v_uid) then
    -- A mesma resposta para "não é presente", "não é teu" e "já acabou": não dá pistas.
    return jsonb_build_object('ok', true, 'e_presente', false);
  end if;
  select * into v_p from public.pedido_presentes
   where order_id = p_order_id and dados_apagados_em is null;
  if not found then
    return jsonb_build_object('ok', true, 'e_presente', false);
  end if;
  return jsonb_build_object(
    'ok', true,
    'e_presente', true,
    'nome', v_p.nome_destinatario,
    'telefone', v_p.telefone_destinatario);
end;
$$;
revoke all on function public.presente_para_estafeta(text) from public, anon;
grant execute on function public.presente_para_estafeta(text) to authenticated;

-- RGPD: apaga nome, telemóvel e mensagem N dias depois de o pedido acabar.
-- Pedido que nunca acabou: apaga 60 dias depois de o presente ser criado.
create or replace function public.presente_limpar_dados_antigos()
returns integer
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_dias integer := greatest(0, public._b14_cfg_int('presente_apagar_dias', 7));
  v_n    integer;
begin
  -- Só o cron (ligação direta do servidor) ou um admin.
  if not (session_user in ('postgres', 'supabase_admin') or public.is_admin()) then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  update public.pedido_presentes p
     set nome_destinatario = null,
         telefone_destinatario = null,
         mensagem = null,
         dados_apagados_em = now(),
         apagado_por = 'cron',
         atualizado_em = now()
   where p.dados_apagados_em is null
     and (
       exists (
         select 1 from public.orders o
          where o.id = p.order_id
            and o.status in ('delivered', 'cancelled', 'rejected')
            and coalesce(o.delivered_at, o.cancelled_at, o.status_updated_at, o.created_at)
                  < now() - make_interval(days => v_dias))
       or p.criado_em < now() - interval '60 days');
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;
revoke all on function public.presente_limpar_dados_antigos() from public, anon, authenticated;

create or replace function public.admin_presente_apagar_dados(p_order_id text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_n integer;
begin
  if not public.is_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  update public.pedido_presentes
     set nome_destinatario = null,
         telefone_destinatario = null,
         mensagem = null,
         dados_apagados_em = now(),
         apagado_por = 'admin',
         atualizado_em = now()
   where order_id = p_order_id
     and dados_apagados_em is null;
  get diagnostics v_n = row_count;
  perform public.log_admin_action(
    'presente_dados_apagados'::text, 'order'::text, p_order_id,
    jsonb_build_object('linhas', v_n));
  return jsonb_build_object('ok', true, 'apagados', v_n);
end;
$$;
revoke all on function public.admin_presente_apagar_dados(text) from public, anon;
grant execute on function public.admin_presente_apagar_dados(text) to authenticated;

-- Painel: lista dos presentes. O telemóvel só vai inteiro enquanto o pedido está em curso.
create or replace function public.admin_presentes_listar(p_limite integer default 100)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_out jsonb;
begin
  if not public.is_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  select coalesce(jsonb_agg(x.linha order by x.criado_em desc), '[]'::jsonb) into v_out
    from (
      select p.criado_em,
             jsonb_build_object(
               'order_id', p.order_id,
               'criado_em', p.criado_em,
               'estado_pedido', o.status,
               'loja', o.vendor_name,
               'comprador', coalesce(u.name, o.customer_name),
               'destinatario', p.nome_destinatario,
               'telefone', case
                 when p.telefone_destinatario is null then null
                 when o.status in ('delivered', 'cancelled', 'rejected')
                   then '•••• ' || right(p.telefone_destinatario, 3)
                 else p.telefone_destinatario end,
               'tem_mensagem', p.mensagem is not null,
               'dados_apagados_em', p.dados_apagados_em,
               'apagado_por', p.apagado_por) as linha
        from public.pedido_presentes p
        left join public.orders o on o.id = p.order_id
        left join public.users u on u.id = p.comprador_id
       order by p.criado_em desc
       limit greatest(1, least(coalesce(p_limite, 100), 500))
    ) x;
  return v_out;
end;
$$;
revoke all on function public.admin_presentes_listar(integer) from public, anon;
grant execute on function public.admin_presentes_listar(integer) to authenticated;

