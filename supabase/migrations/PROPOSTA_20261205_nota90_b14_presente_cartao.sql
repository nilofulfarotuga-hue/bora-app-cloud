-- PROPOSTA — nota-90-2026-12-05 · bloco B14 · Presente e cartão-presente
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO (parte B, cartão-presente).
-- NÃO APLICADA. Quem aplica é o dono, tal como está (é idempotente: pode
-- correr duas vezes). Ler primeiro docs/propostas/nota-90-2026-12-05/b14/DINHEIRO.md.
-- Autorização: Danilo, 05/12/2026 10:02, "Eu autorizo fazer o que mexe com o
-- dinheiro aí", só com os valores do bloco (10, 20, 50 € ou valor livre entre
-- 5 € e 150 €; validade 24 meses).
--
-- O QUE FAZ
--   A. ENVIAR COMO PRESENTE (não mexe em dinheiro: o pedido e o preço são os de sempre)
--     A1. Interruptor feature_enviar_presente (nasce DESLIGADO) e
--         presente_apagar_dias (7), presente_link_base_url.
--     A2. Tabela pedido_presentes (uma linha por pedido): nome, telemóvel e
--         mensagem de quem recebe, e o código do link público. RLS: lê o
--         comprador e o admin; ninguém escreve direto.
--     A3. presente_gravar(pedido, nome, telemóvel, mensagem): o comprador
--         grava os dados logo a seguir à criação do pedido.
--         presente_meu(pedido): o comprador volta a ler (e o link).
--     A4. presente_ver(código): a página pública (web/presente.html, sem
--         conta). Devolve só estado, hora prevista, nome da loja, mensagem,
--         primeiros nomes e o PIN de entrega (o mesmo que o estafeta pede).
--         Nunca morada, preço, telemóvel nem apelidos.
--     A5. presente_para_estafeta(pedido): o estafeta DESSE pedido, enquanto
--         o tem em curso, lê o nome e o telemóvel de quem recebe.
--     A6. RGPD: presente_limpar_dados_antigos() apaga nome, telemóvel e
--         mensagem N dias depois de o pedido acabar (cron diário), e
--         admin_presente_apagar_dados apaga na hora.
--     A7. Painel: admin_presentes_listar.
--
--   B. CARTÃO-PRESENTE BORA (DINHEIRO)
--     B1. Interruptor feature_cartao_presente (nasce DESLIGADO) e os valores
--         configuráveis (cartao_presente_*).
--     B2. Tabela cartoes_presente (código de resgate guardado só em hash
--         SHA-256) e cartao_presente_tentativas (trava de tentativas).
--     B3. MUDANÇA MÍNIMA À CARTEIRA (porquê em baixo):
--           - wallet_transactions_kind_check ganha o tipo 'gift_card';
--           - wallet_credit_generic ganha o tipo 'gift_card' e um 6.º
--             parâmetro opcional p_idempotency_key (a chave única da linha).
--     B4. Só o servidor (service_role, pelas Edge cartao-presente-pagamento e
--         cartao-presente-confirmar): cartao_presente_criar, _ligar_pagamento,
--         _marcar_pago, _marcar_cancelado.
--     B5. Cliente: cartao_presente_ver, cartao_presente_resgatar,
--         cartoes_presente_meus, cartao_presente_regenerar_codigo.
--     B6. Cron: cartao_presente_expirar (diário) e
--         cartao_presente_cron_confirmar (de 15 em 15 min chama a Edge que vai
--         à Stripe ver os pagamentos que ficaram a meio).
--     B7. Painel: admin_cartoes_presente_resumo, _listar, admin_cartao_presente_ver,
--         _pedir_reembolso, _cancelar_reembolso, _fechar_reembolso.
--         Pedir reembolso NÃO chama a Stripe: fica um pedido por aprovar.
--
-- PORQUÊ A MUDANÇA NA CARTEIRA (B3)
--   A função oficial de crédito, wallet_credit_generic, tal como está em
--   produção (lida a 05/12/2026), (1) só aceita os tipos cashback, referral e
--   admin_grant, e (2) não deixa passar a idempotency_key da linha. Um
--   cartão-presente resgatado não é oferta do admin nem cashback: é dinheiro
--   que o cliente já pagou, e o contabilista tem de o ver à parte. E a chave
--   única por cartão ('gift_card:<id>') é a segunda tranca contra creditar
--   duas vezes (a primeira é o estado do próprio cartão, na mesma transação).
--   Ninguém chama hoje wallet_credit_generic (nem funções da base, nem Edge,
--   nem a app): a troca de assinatura não parte nenhum caminho existente.
--   ATENÇÃO a quem junta blocos: se outro bloco desta missão também mexer em
--   wallet_credit_generic, as listas de tipos têm de ser juntas à mão.
--
-- NÃO TOCA
--   orders (só lê), drivers (só lê), ledger_entries, bora_tokens, payouts,
--   post_order_to_ledger, apply_order_financial_split, _create_order_core,
--   quote_order_pricing, stripe-webhook. Nenhum preço, taxa, comissão ou
--   ganho muda.
--
-- ORDEM
--   1. Este ficheiro.  2. Deploy das Edge cartao-presente-pagamento e
--   cartao-presente-confirmar.  3. Prova real com 1 cartão de 5 €.
--   4. Só então ligar os interruptores no painel.
--
-- COMO SE REVERTE
--   Desligar já, sem migração (nada novo se vende nem se resgata):
--     select public.admin_update_setting('feature_cartao_presente', 'false'::jsonb);
--     select public.admin_update_setting('feature_enviar_presente', 'false'::jsonb);
--   Os cartões já pagos continuam na tabela (é dinheiro de clientes): com o
--   interruptor desligado ninguém resgata; para devolver, pedir reembolso no
--   painel, um a um. Desfazer o esquema (só sem cartões pagos por resgatar):
--     select cron.unschedule('cartao-presente-expirar');
--     select cron.unschedule('cartao-presente-confirmar-pendentes');
--     select cron.unschedule('presentes-rgpd-limpeza');
--     drop function if exists public.admin_cartao_presente_fechar_reembolso(uuid, text);
--     drop function if exists public.admin_cartao_presente_cancelar_reembolso(uuid);
--     drop function if exists public.admin_cartao_presente_pedir_reembolso(uuid, text);
--     drop function if exists public.admin_cartao_presente_ver(uuid);
--     drop function if exists public.admin_cartoes_presente_listar(text, integer);
--     drop function if exists public.admin_cartoes_presente_resumo(integer);
--     drop function if exists public.cartao_presente_cron_confirmar();
--     drop function if exists public.cartao_presente_expirar();
--     drop function if exists public.cartao_presente_regenerar_codigo(uuid);
--     drop function if exists public.cartoes_presente_meus();
--     drop function if exists public.cartao_presente_resgatar(text);
--     drop function if exists public.cartao_presente_ver(text);
--     drop function if exists public.cartao_presente_marcar_cancelado(uuid, text);
--     drop function if exists public.cartao_presente_marcar_pago(uuid, text, integer);
--     drop function if exists public.cartao_presente_ligar_pagamento(uuid, text, text);
--     drop function if exists public.cartao_presente_criar(uuid, integer, text, text, text);
--     drop function if exists public.admin_presente_apagar_dados(text);
--     drop function if exists public.admin_presentes_listar(integer);
--     drop function if exists public.presente_limpar_dados_antigos();
--     drop function if exists public.presente_para_estafeta(text);
--     drop function if exists public.presente_ver(text);
--     drop function if exists public.presente_meu(text);
--     drop function if exists public.presente_gravar(text, text, text, text);
--     drop table if exists public.cartao_presente_tentativas;
--     drop table if exists public.cartoes_presente;
--     drop table if exists public.pedido_presentes;
--   A carteira: as linhas 'gift_card' já escritas em wallet_transactions NÃO se
--   apagam (o livro é só de acrescentar). Repor a função antiga só se não
--   houver nenhuma linha desse tipo:
--     drop function if exists public.wallet_credit_generic(uuid, integer, text, text, text, text);
--     e recriar a de 5 parâmetros a partir de
--     supabase/migrations/20260430120000_client_wallets.sql.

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
revoke all on public.pedido_presentes from public, anon;
grant select on public.pedido_presentes to authenticated;

drop policy if exists pedido_presentes_le_comprador on public.pedido_presentes;
create policy pedido_presentes_le_comprador on public.pedido_presentes
  for select to authenticated
  using (comprador_id = auth.uid());

drop policy if exists pedido_presentes_le_admin on public.pedido_presentes;
create policy pedido_presentes_le_admin on public.pedido_presentes
  for select to authenticated
  using (public.is_admin());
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

-- ════════════════════════════════════════════════════════════════════════════
-- B. CARTÃO-PRESENTE (DINHEIRO)
-- ════════════════════════════════════════════════════════════════════════════

-- B3. A carteira aprende o tipo 'gift_card'.
-- Acrescenta-se à lista QUE LÁ ESTIVER (não se perde um tipo que outro bloco tenha juntado).
do $$
declare
  v_def text;
begin
  select pg_get_constraintdef(c.oid) into v_def
    from pg_constraint c
   where c.conrelid = 'public.wallet_transactions'::regclass
     and c.conname = 'wallet_transactions_kind_check';
  if v_def is null then
    raise exception 'wallet_transactions_kind_check não existe: rever antes de aplicar';
  end if;
  if position('''gift_card''' in v_def) = 0 then
    if position('ARRAY[' in v_def) = 0 then
      raise exception 'wallet_transactions_kind_check tem um formato inesperado: %', v_def;
    end if;
    v_def := replace(v_def, 'ARRAY[', 'ARRAY[''gift_card''::text, ');
    alter table public.wallet_transactions drop constraint wallet_transactions_kind_check;
    execute 'alter table public.wallet_transactions add constraint wallet_transactions_kind_check ' || v_def;
  end if;
end $$;

-- wallet_credit_generic: o corpo é o de produção (05/12/2026) com DUAS mudanças:
--   (1) aceita o tipo 'gift_card';
--   (2) 6.º parâmetro opcional p_idempotency_key: com chave, a linha leva-a
--       (wallet_transactions.idempotency_key é UNIQUE) e uma segunda chamada
--       com a mesma chave não credita nada e diz already_credited.
-- 'gift_card' EXIGE chave. Sem chave, tudo como antes.
drop function if exists public.wallet_credit_generic(uuid, integer, text, text, text);
create or replace function public.wallet_credit_generic(
  p_user_id          uuid,
  p_amount_cents     integer,
  p_kind             text,
  p_reason           text,
  p_related_order_id text default null,
  p_idempotency_key  text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_chave text := nullif(btrim(coalesce(p_idempotency_key, '')), '');
begin
  if p_amount_cents <= 0 then raise exception 'amount_must_be_positive'; end if;
  if p_kind not in ('cashback', 'referral', 'admin_grant', 'gift_card') then
    raise exception 'invalid_kind: %', p_kind;
  end if;
  if p_kind = 'gift_card' and v_chave is null then
    raise exception 'idempotency_key_required';
  end if;
  if v_chave is not null
     and exists (select 1 from public.wallet_transactions where idempotency_key = v_chave) then
    return jsonb_build_object('success', true, 'already_credited', true, 'credited_cents', 0);
  end if;
  insert into public.client_wallets (user_id, free_balance_cents, updated_at)
  values (p_user_id, p_amount_cents, now())
  on conflict (user_id) do update
    set free_balance_cents = public.client_wallets.free_balance_cents + excluded.free_balance_cents,
        updated_at = now();
  insert into public.wallet_transactions (user_id, amount_cents, kind, reason, related_order_id, idempotency_key)
  values (p_user_id, p_amount_cents, p_kind, p_reason, p_related_order_id, v_chave);
  return jsonb_build_object('success', true, 'credited_cents', p_amount_cents);
end;
$$;
-- Como em produção: só o servidor chama (as funções SECURITY DEFINER deste ficheiro chamam como dono).
revoke all on function public.wallet_credit_generic(uuid, integer, text, text, text, text) from public, anon, authenticated;
grant execute on function public.wallet_credit_generic(uuid, integer, text, text, text, text) to service_role;

-- B2. Os cartões.
create table if not exists public.cartoes_presente (
  id                    uuid primary key default gen_random_uuid(),
  codigo_hash           text not null unique,
  codigo_fim            text not null,
  valor_cents           integer not null check (valor_cents > 0),
  comprador_id          uuid not null references auth.users (id),
  estado                text not null default 'por_pagar'
                          check (estado in ('por_pagar', 'pago', 'resgatado', 'expirado', 'reembolsado', 'cancelado')),
  metodo                text check (metodo is null or metodo in ('card', 'mbway')),
  payment_intent_id     text unique,
  stripe_account        text,
  para_nome             text,
  mensagem              text,
  criado_em             timestamptz not null default now(),
  pago_em               timestamptz,
  expira_em             timestamptz,
  resgatado_em          timestamptz,
  resgatado_por         uuid references auth.users (id),
  expirado_em           timestamptz,
  cancelado_em          timestamptz,
  cancelado_motivo      text,
  reembolso_pedido_em   timestamptz,
  reembolso_pedido_por  uuid references auth.users (id),
  reembolso_motivo      text,
  reembolsado_em        timestamptz,
  reembolso_referencia  text,
  constraint cartoes_presente_mensagem_curta check (mensagem is null or length(mensagem) <= 200),
  constraint cartoes_presente_pago_tem_datas check (
    estado not in ('pago', 'resgatado', 'expirado', 'reembolsado')
    or (pago_em is not null and expira_em is not null and payment_intent_id is not null)),
  constraint cartoes_presente_resgatado_tem_dono check (
    (estado = 'resgatado') = (resgatado_por is not null and resgatado_em is not null))
);
comment on table public.cartoes_presente is
  'nota-90 B14: cartões-presente Bora. O código de resgate só existe em hash (SHA-256). Um cartão pago e por resgatar é dinheiro de clientes (passivo), não receita.';
comment on column public.cartoes_presente.estado is
  'por_pagar → pago → resgatado | expirado | reembolsado. cancelado = nunca foi pago (a Stripe confirmou o pagamento cancelado).';
create index if not exists cartoes_presente_comprador_idx on public.cartoes_presente (comprador_id, criado_em desc);
create index if not exists cartoes_presente_estado_idx on public.cartoes_presente (estado, criado_em);

alter table public.cartoes_presente enable row level security;
revoke all on public.cartoes_presente from public, anon;
grant select on public.cartoes_presente to authenticated;

drop policy if exists cartoes_presente_le_comprador on public.cartoes_presente;
create policy cartoes_presente_le_comprador on public.cartoes_presente
  for select to authenticated
  using (comprador_id = auth.uid());

drop policy if exists cartoes_presente_le_quem_resgatou on public.cartoes_presente;
create policy cartoes_presente_le_quem_resgatou on public.cartoes_presente
  for select to authenticated
  using (resgatado_por = auth.uid());

drop policy if exists cartoes_presente_le_admin on public.cartoes_presente;
create policy cartoes_presente_le_admin on public.cartoes_presente
  for select to authenticated
  using (public.is_admin());
-- Sem políticas de escrita: só as funções deste ficheiro mexem no estado.

create table if not exists public.cartao_presente_tentativas (
  id        bigint generated always as identity primary key,
  user_id   uuid not null,
  certo     boolean not null,
  criado_em timestamptz not null default now()
);
comment on table public.cartao_presente_tentativas is
  'nota-90 B14: cada código de cartão-presente tentado por uma conta (trava de tentativas por hora).';
create index if not exists cartao_presente_tentativas_conta_idx
  on public.cartao_presente_tentativas (user_id, criado_em desc);

alter table public.cartao_presente_tentativas enable row level security;
revoke all on public.cartao_presente_tentativas from public, anon;
grant select on public.cartao_presente_tentativas to authenticated;

drop policy if exists cartao_presente_tentativas_le_admin on public.cartao_presente_tentativas;
create policy cartao_presente_tentativas_le_admin on public.cartao_presente_tentativas
  for select to authenticated
  using (public.is_admin());

-- Código de resgate: 20 caracteres de um alfabeto de 32 sem 0/O/1/I (100 bits ao acaso).
create or replace function public._cartao_presente_normalizar(p_codigo text)
returns text
language sql
immutable
set search_path to 'public'
as $$
  select regexp_replace(upper(coalesce(p_codigo, '')), '[^A-Z0-9]', '', 'g');
$$;
revoke all on function public._cartao_presente_normalizar(text) from public, anon, authenticated;

create or replace function public._cartao_presente_hash(p_codigo text)
returns text
language sql
immutable
set search_path to 'public'
as $$
  select encode(sha256(convert_to(public._cartao_presente_normalizar(p_codigo), 'UTF8')), 'hex');
$$;
revoke all on function public._cartao_presente_hash(text) from public, anon, authenticated;

create or replace function public._cartao_presente_gerar_codigo()
returns text
language plpgsql
volatile
set search_path to 'public'
as $$
declare
  v_alfabeto constant text := '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  v_bytes bytea := sha256(
    uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid()));
  v_out text := '';
begin
  for i in 0..19 loop
    v_out := v_out || substr(v_alfabeto, (get_byte(v_bytes, i) & 31) + 1, 1);
  end loop;
  return v_out;
end;
$$;
revoke all on function public._cartao_presente_gerar_codigo() from public, anon, authenticated;

create or replace function public._cartao_presente_url(p_codigo text)
returns text
language sql
stable
security definer
set search_path to 'public'
as $$
  select public._b14_cfg_txt('cartao_presente_link_base_url', 'https://app.boraguarda.com/#/cartao/') || p_codigo;
$$;
revoke all on function public._cartao_presente_url(text) from public, anon, authenticated;

-- B4. Só o servidor. Cria o cartão 'por_pagar' (com todas as travas) e devolve
-- o código em claro UMA vez; na base fica só o hash.
create or replace function public.cartao_presente_criar(
  p_comprador   uuid,
  p_valor_cents integer,
  p_metodo      text,
  p_para_nome   text default null,
  p_mensagem    text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_min     integer := public._b14_cfg_int('cartao_presente_min_cents', 500);
  v_max     integer := public._b14_cfg_int('cartao_presente_max_cents', 15000);
  v_dia     integer := greatest(1, public._b14_cfg_int('cartao_presente_compras_dia', 3));
  v_teto    integer := greatest(0, public._b14_cfg_int('cartao_presente_teto_dia_cents', 50000));
  v_meses   integer := greatest(1, public._b14_cfg_int('cartao_presente_validade_meses', 24));
  v_n       integer;
  v_soma    bigint;
  v_cod     text;
  v_id      uuid;
  v_nome    text := nullif(regexp_replace(btrim(coalesce(p_para_nome, '')), '\s+', ' ', 'g'), '');
  v_msg     text := nullif(btrim(coalesce(p_mensagem, '')), '');
begin
  if not public._b14_cfg_bool('feature_cartao_presente', false) then
    return jsonb_build_object('ok', false, 'erro', 'desligado');
  end if;
  if p_comprador is null or not exists (select 1 from auth.users u where u.id = p_comprador) then
    return jsonb_build_object('ok', false, 'erro', 'sem_sessao');
  end if;
  -- A conta de visitante é partilhada por muita gente: não compra cartões.
  if exists (select 1 from auth.users u where u.id = p_comprador and lower(u.email) = 'guest@bora.com') then
    return jsonb_build_object('ok', false, 'erro', 'conta_convidado');
  end if;
  if p_metodo is null or p_metodo not in ('card', 'mbway') then
    return jsonb_build_object('ok', false, 'erro', 'metodo_invalido');
  end if;
  if p_valor_cents is null or p_valor_cents < v_min or p_valor_cents > v_max then
    return jsonb_build_object('ok', false, 'erro', 'valor_invalido', 'min_cents', v_min, 'max_cents', v_max);
  end if;
  if v_nome is not null and length(v_nome) > 60 then
    return jsonb_build_object('ok', false, 'erro', 'nome_invalido');
  end if;
  if v_msg is not null and length(v_msg) > 200 then
    return jsonb_build_object('ok', false, 'erro', 'mensagem_longa');
  end if;

  -- Uma compra de cada vez (os limites contam-se sem corridas). Pouco volume: chega um trinco só.
  perform pg_advisory_xact_lock(hashtextextended('cartao_presente_criar', 0));

  select count(*) into v_n
    from public.cartoes_presente c
   where c.comprador_id = p_comprador
     and c.estado <> 'cancelado'
     and c.criado_em > now() - interval '24 hours';
  if v_n >= v_dia then
    return jsonb_build_object('ok', false, 'erro', 'limite_diario', 'limite', v_dia);
  end if;

  select coalesce(sum(c.valor_cents), 0) into v_soma
    from public.cartoes_presente c
   where c.estado <> 'cancelado'
     and c.criado_em > now() - interval '24 hours';
  if v_soma + p_valor_cents > v_teto then
    return jsonb_build_object('ok', false, 'erro', 'limite_global');
  end if;

  v_cod := public._cartao_presente_gerar_codigo();
  insert into public.cartoes_presente
    (codigo_hash, codigo_fim, valor_cents, comprador_id, estado, metodo, para_nome, mensagem)
  values
    (public._cartao_presente_hash(v_cod), right(v_cod, 4), p_valor_cents, p_comprador,
     'por_pagar', p_metodo, v_nome, v_msg)
  returning id into v_id;

  return jsonb_build_object(
    'ok', true,
    'id', v_id,
    'codigo', v_cod,
    'url', public._cartao_presente_url(v_cod),
    'valor_cents', p_valor_cents,
    'validade_meses', v_meses);
end;
$$;
revoke all on function public.cartao_presente_criar(uuid, integer, text, text, text) from public, anon, authenticated;
grant execute on function public.cartao_presente_criar(uuid, integer, text, text, text) to service_role;

create or replace function public.cartao_presente_ligar_pagamento(
  p_id                uuid,
  p_payment_intent_id text,
  p_stripe_account    text
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_n integer;
begin
  if p_payment_intent_id is null or p_payment_intent_id !~ '^pi_' then
    return jsonb_build_object('ok', false, 'erro', 'pagamento_invalido');
  end if;
  update public.cartoes_presente
     set payment_intent_id = p_payment_intent_id,
         stripe_account = case when p_stripe_account = 'empresa' then 'empresa' else 'pessoal' end
   where id = p_id
     and estado = 'por_pagar'
     and payment_intent_id is null;
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', v_n = 1);
end;
$$;
revoke all on function public.cartao_presente_ligar_pagamento(uuid, text, text) from public, anon, authenticated;
grant execute on function public.cartao_presente_ligar_pagamento(uuid, text, text) to service_role;

-- Só depois de a Edge ter lido na Stripe que o pagamento está 'succeeded'.
-- Marca 'pago' UMA vez; o pagamento e o valor têm de ser os deste cartão.
create or replace function public.cartao_presente_marcar_pago(
  p_id                    uuid,
  p_payment_intent_id     text,
  p_valor_recebido_cents  integer
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_c     public.cartoes_presente%rowtype;
  v_meses integer := greatest(1, public._b14_cfg_int('cartao_presente_validade_meses', 24));
  v_aviso text;
begin
  select * into v_c from public.cartoes_presente where id = p_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'nao_encontrado');
  end if;
  if v_c.estado in ('pago', 'resgatado', 'expirado', 'reembolsado') then
    return jsonb_build_object('ok', true, 'ja_estava', true, 'estado', v_c.estado);
  end if;

  if v_c.estado = 'cancelado' then
    v_aviso := 'Cartão-presente ' || p_id::text || ': a Stripe diz PAGO mas o cartão estava cancelado. Ver o pagamento e devolver ou reativar à mão.';
  elsif v_c.payment_intent_id is distinct from p_payment_intent_id then
    v_aviso := 'Cartão-presente ' || p_id::text || ': pagamento ' || coalesce(p_payment_intent_id, '(vazio)') || ' não é o deste cartão.';
  elsif p_valor_recebido_cents is distinct from v_c.valor_cents then
    v_aviso := 'Cartão-presente ' || p_id::text || ': a Stripe recebeu ' || coalesce(p_valor_recebido_cents::text, '?') || ' cêntimos e o cartão vale ' || v_c.valor_cents::text || '. Não foi marcado como pago.';
  end if;
  if v_aviso is not null then
    -- Um aviso por cartão por dia (a ronda de 15 em 15 min não enche o painel).
    if not exists (select 1 from public.admin_notifications n
                    where n.event_type = 'cartao_presente_por_rever'
                      and n.entity_id = p_id::text
                      and n.created_at > now() - interval '24 hours') then
      insert into public.admin_notifications (event_type, severity, entity_type, entity_id, summary, payload, deep_link)
      values ('cartao_presente_por_rever', 'critical', 'cartao_presente', p_id::text, v_aviso,
              jsonb_build_object('payment_intent_id', p_payment_intent_id, 'valor_recebido_cents', p_valor_recebido_cents,
                                 'valor_cents', v_c.valor_cents, 'estado', v_c.estado),
              '/admin/cartoes-presente');
    end if;
    return jsonb_build_object('ok', false, 'erro', 'por_rever', 'estado', v_c.estado);
  end if;

  update public.cartoes_presente
     set estado = 'pago',
         pago_em = now(),
         expira_em = now() + make_interval(months => v_meses)
   where id = p_id;
  return jsonb_build_object('ok', true, 'ja_estava', false, 'estado', 'pago');
end;
$$;
revoke all on function public.cartao_presente_marcar_pago(uuid, text, integer) from public, anon, authenticated;
grant execute on function public.cartao_presente_marcar_pago(uuid, text, integer) to service_role;

-- Só depois de a Stripe confirmar o pagamento CANCELADO (ou de nunca ter havido pagamento).
create or replace function public.cartao_presente_marcar_cancelado(p_id uuid, p_motivo text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_n integer;
begin
  update public.cartoes_presente
     set estado = 'cancelado',
         cancelado_em = now(),
         cancelado_motivo = left(coalesce(nullif(btrim(p_motivo), ''), 'sem motivo'), 200)
   where id = p_id
     and estado = 'por_pagar';
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', v_n = 1);
end;
$$;
revoke all on function public.cartao_presente_marcar_cancelado(uuid, text) from public, anon, authenticated;
grant execute on function public.cartao_presente_marcar_cancelado(uuid, text) to service_role;

-- B5. Trava de tentativas: devolve quantas falhas a conta tem na última hora.
create or replace function public._cartao_presente_falhas(p_uid uuid)
returns integer
language sql
stable
security definer
set search_path to 'public'
as $$
  select count(*)::integer
    from public.cartao_presente_tentativas t
   where t.user_id = p_uid
     and not t.certo
     and t.criado_em > now() - interval '1 hour';
$$;
revoke all on function public._cartao_presente_falhas(uuid) from public, anon, authenticated;

-- Por que razão este cartão não se pode resgatar agora (null = pode).
create or replace function public._cartao_presente_recusa(
  p_c   public.cartoes_presente,
  p_uid uuid
)
returns text
language plpgsql
stable
security definer
set search_path to 'public'
as $$
begin
  if p_c.estado in ('por_pagar', 'cancelado') then
    return 'nao_pago';
  end if;
  if p_c.estado = 'reembolsado' then
    return 'reembolsado';
  end if;
  if p_c.estado = 'resgatado' then
    return 'ja_resgatado';
  end if;
  if p_c.estado = 'expirado' or p_c.expira_em is null or p_c.expira_em <= now() then
    return 'expirado';
  end if;
  if p_c.estado <> 'pago' then
    return 'nao_pago';
  end if;
  -- Com um pedido de reembolso por decidir, o cartão fica parado (senão pagava-se duas vezes).
  if p_c.reembolso_pedido_em is not null then
    return 'em_revisao';
  end if;
  if p_c.comprador_id = p_uid
     and not public._b14_cfg_bool('cartao_presente_resgate_proprio', true) then
    return 'proprio_nao_permitido';
  end if;
  return null;
end;
$$;
revoke all on function public._cartao_presente_recusa(public.cartoes_presente, uuid) from public, anon, authenticated;

-- Ver o cartão antes de resgatar (valor, de quem, mensagem, validade). Com sessão.
-- Um código que não existe conta como tentativa falhada (não serve de oráculo).
create or replace function public.cartao_presente_ver(p_codigo text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_uid    uuid := auth.uid();
  v_max    integer := greatest(1, public._b14_cfg_int('cartao_presente_tentativas_hora', 5));
  v_falhas integer;
  v_c      public.cartoes_presente%rowtype;
  v_recusa text;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'erro', 'sem_sessao');
  end if;
  if not public._b14_cfg_bool('feature_cartao_presente', false) then
    return jsonb_build_object('ok', false, 'erro', 'desligado');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('cartao_presente_conta:' || v_uid::text, 0));
  v_falhas := public._cartao_presente_falhas(v_uid);
  if v_falhas >= v_max then
    return jsonb_build_object('ok', false, 'erro', 'bloqueado');
  end if;

  select * into v_c from public.cartoes_presente
   where codigo_hash = public._cartao_presente_hash(p_codigo);
  if not found then
    insert into public.cartao_presente_tentativas (user_id, certo) values (v_uid, false);
    return jsonb_build_object('ok', false, 'erro', 'codigo_invalido',
                              'tentativas_restantes', greatest(0, v_max - v_falhas - 1));
  end if;

  v_recusa := public._cartao_presente_recusa(v_c, v_uid);
  return jsonb_build_object(
    'ok', true,
    'pode_resgatar', v_recusa is null,
    'motivo', v_recusa,
    'resgatado_por_mim', v_c.estado = 'resgatado' and v_c.resgatado_por = v_uid,
    'valor_cents', v_c.valor_cents,
    'de', (select public._b14_primeiro_nome(u.name) from public.users u where u.id = v_c.comprador_id),
    'para', v_c.para_nome,
    'mensagem', v_c.mensagem,
    'expira_em', v_c.expira_em,
    'e_meu', v_c.comprador_id = v_uid);
end;
$$;
revoke all on function public.cartao_presente_ver(text) from public, anon;
grant execute on function public.cartao_presente_ver(text) to authenticated;

-- O RESGATE. O valor entra na Carteira Bora como saldo livre, pela função
-- oficial, UMA vez: (1) a linha do cartão fica trancada e só passa de 'pago'
-- a 'resgatado' aqui; (2) a linha da carteira leva a chave 'gift_card:<id>',
-- que é UNIQUE em wallet_transactions.
create or replace function public.cartao_presente_resgatar(p_codigo text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_uid    uuid := auth.uid();
  v_max    integer := greatest(1, public._b14_cfg_int('cartao_presente_tentativas_hora', 5));
  v_falhas integer;
  v_c      public.cartoes_presente%rowtype;
  v_recusa text;
  v_res    jsonb;
  v_saldo  integer;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'erro', 'sem_sessao');
  end if;
  if not public._b14_cfg_bool('feature_cartao_presente', false) then
    return jsonb_build_object('ok', false, 'erro', 'desligado');
  end if;
  -- A conta de visitante é partilhada: o saldo ia parar a toda a gente.
  if exists (select 1 from auth.users u where u.id = v_uid and lower(u.email) = 'guest@bora.com') then
    return jsonb_build_object('ok', false, 'erro', 'conta_convidado');
  end if;

  perform pg_advisory_xact_lock(hashtextextended('cartao_presente_conta:' || v_uid::text, 0));
  v_falhas := public._cartao_presente_falhas(v_uid);
  if v_falhas >= v_max then
    return jsonb_build_object('ok', false, 'erro', 'bloqueado');
  end if;

  select * into v_c from public.cartoes_presente
   where codigo_hash = public._cartao_presente_hash(p_codigo)
   for update;
  if not found then
    insert into public.cartao_presente_tentativas (user_id, certo) values (v_uid, false);
    return jsonb_build_object('ok', false, 'erro', 'codigo_invalido',
                              'tentativas_restantes', greatest(0, v_max - v_falhas - 1));
  end if;

  v_recusa := public._cartao_presente_recusa(v_c, v_uid);
  if v_recusa is not null then
    -- Passou o prazo e o cron ainda não o marcou: fica marcado já.
    if v_recusa = 'expirado' and v_c.estado = 'pago' then
      update public.cartoes_presente
         set estado = 'expirado', expirado_em = now()
       where id = v_c.id;
    end if;
    return jsonb_build_object(
      'ok', false, 'erro', v_recusa,
      'resgatado_por_mim', v_c.estado = 'resgatado' and v_c.resgatado_por = v_uid);
  end if;

  v_res := public.wallet_credit_generic(
    v_uid, v_c.valor_cents, 'gift_card'::text,
    'Cartão-presente Bora ····' || v_c.codigo_fim,
    null::text, 'gift_card:' || v_c.id::text);

  if coalesce((v_res ->> 'already_credited')::boolean, false)
     or coalesce((v_res ->> 'success')::boolean, false) is not true then
    -- A carteira já tinha este cartão creditado e o cartão não estava como
    -- resgatado: não se credita outra vez; o admin tem de ver.
    insert into public.admin_notifications (event_type, severity, entity_type, entity_id, summary, payload, deep_link)
    values ('cartao_presente_por_rever', 'critical', 'cartao_presente', v_c.id::text,
            'Cartão-presente ' || v_c.id::text || ': a carteira já tem este cartão creditado mas o cartão não estava resgatado. Não foi creditado outra vez.',
            jsonb_build_object('resposta_carteira', v_res, 'conta', v_uid), '/admin/cartoes-presente');
    return jsonb_build_object('ok', false, 'erro', 'ja_resgatado', 'resgatado_por_mim', false);
  end if;

  update public.cartoes_presente
     set estado = 'resgatado',
         resgatado_em = now(),
         resgatado_por = v_uid
   where id = v_c.id;
  insert into public.cartao_presente_tentativas (user_id, certo) values (v_uid, true);

  select w.free_balance_cents into v_saldo from public.client_wallets w where w.user_id = v_uid;
  return jsonb_build_object(
    'ok', true,
    'valor_cents', v_c.valor_cents,
    'saldo_cents', v_saldo);
end;
$$;
revoke all on function public.cartao_presente_resgatar(text) from public, anon;
grant execute on function public.cartao_presente_resgatar(text) to authenticated;

-- Os cartões que EU comprei (sem o código: esse só existe em hash).
create or replace function public.cartoes_presente_meus()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_uid uuid := auth.uid();
  v_out jsonb;
begin
  if v_uid is null then
    return '[]'::jsonb;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', c.id,
           'valor_cents', c.valor_cents,
           'estado', case when c.estado = 'pago' and c.expira_em <= now() then 'expirado' else c.estado end,
           'codigo_fim', c.codigo_fim,
           'para_nome', c.para_nome,
           'criado_em', c.criado_em,
           'pago_em', c.pago_em,
           'expira_em', c.expira_em,
           'resgatado_em', c.resgatado_em,
           'em_revisao', c.reembolso_pedido_em is not null and c.estado = 'pago'
         ) order by c.criado_em desc), '[]'::jsonb)
    into v_out
    from public.cartoes_presente c
   where c.comprador_id = v_uid
     and c.estado <> 'cancelado';
  return v_out;
end;
$$;
revoke all on function public.cartoes_presente_meus() from public, anon;
grant execute on function public.cartoes_presente_meus() to authenticated;

-- Perdi o link (ou mandei à pessoa errada): o comprador pede um código novo.
-- O antigo deixa de valer. Só enquanto o cartão está pago e por resgatar.
create or replace function public.cartao_presente_regenerar_codigo(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_uid uuid := auth.uid();
  v_c   public.cartoes_presente%rowtype;
  v_cod text;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'erro', 'sem_sessao');
  end if;
  select * into v_c from public.cartoes_presente
   where id = p_id and comprador_id = v_uid
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'nao_encontrado');
  end if;
  if v_c.estado <> 'pago' or v_c.expira_em <= now() then
    return jsonb_build_object('ok', false, 'erro', 'estado', 'estado', v_c.estado);
  end if;
  if v_c.reembolso_pedido_em is not null then
    return jsonb_build_object('ok', false, 'erro', 'em_revisao');
  end if;
  v_cod := public._cartao_presente_gerar_codigo();
  update public.cartoes_presente
     set codigo_hash = public._cartao_presente_hash(v_cod),
         codigo_fim = right(v_cod, 4)
   where id = p_id;
  return jsonb_build_object('ok', true, 'codigo', v_cod, 'url', public._cartao_presente_url(v_cod));
end;
$$;
revoke all on function public.cartao_presente_regenerar_codigo(uuid) from public, anon;
grant execute on function public.cartao_presente_regenerar_codigo(uuid) to authenticated;

-- B6. Cron diário: cartões pagos que passaram o prazo ficam 'expirado', e as
-- tentativas com mais de 7 dias saem.
create or replace function public.cartao_presente_expirar()
returns integer
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_n integer;
begin
  if not (session_user in ('postgres', 'supabase_admin') or public.is_admin()) then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  update public.cartoes_presente
     set estado = 'expirado', expirado_em = now()
   where estado = 'pago'
     and expira_em <= now()
     and reembolso_pedido_em is null;
  get diagnostics v_n = row_count;
  delete from public.cartao_presente_tentativas where criado_em < now() - interval '7 days';
  return v_n;
end;
$$;
revoke all on function public.cartao_presente_expirar() from public, anon, authenticated;

-- Cron de 15 em 15 min: chama a Edge que vai à Stripe ver os cartões 'por_pagar'
-- que ficaram a meio (a app fechou antes de confirmar). Molde: run_payments_reconciler_cobrancas.
create or replace function public.cartao_presente_cron_confirmar()
returns bigint
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_url text;
  v_key text;
  v_req bigint;
begin
  if not (session_user in ('postgres', 'supabase_admin') or public.is_admin()) then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  if not exists (select 1 from public.cartoes_presente
                  where estado = 'por_pagar' and criado_em < now() - interval '10 minutes') then
    return null;
  end if;
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'project_url' limit 1;
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'service_role_key' limit 1;
  if v_url is null or v_key is null then
    raise warning '[cartao_presente_cron_confirmar] segredos do vault em falta';
    return null;
  end if;
  select net.http_post(
    url := v_url || '/functions/v1/cartao-presente-confirmar',
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_key),
    body := '{"modo":"pendentes"}'::jsonb,
    timeout_milliseconds := 55000
  ) into v_req;
  return v_req;
end;
$$;
revoke all on function public.cartao_presente_cron_confirmar() from public, anon, authenticated;

-- B7. Painel admin.
-- Vendidos, resgatados, expirados e reembolsados por mês (hora de Lisboa), em
-- número e em cêntimos, e o que está POR RESGATAR (dinheiro de clientes).
create or replace function public.admin_cartoes_presente_resumo(p_meses integer default 12)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_meses integer := greatest(1, least(coalesce(p_meses, 12), 36));
  v_linhas jsonb;
  v_total  jsonb;
begin
  if not public.is_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;

  with meses as (
    select (date_trunc('month', now() at time zone 'Europe/Lisbon') - make_interval(months => g))::date as mes
      from generate_series(0, v_meses - 1) g
  ), c as (
    select *,
           date_trunc('month', pago_em at time zone 'Europe/Lisbon')::date        as mes_pago,
           date_trunc('month', resgatado_em at time zone 'Europe/Lisbon')::date   as mes_resgate,
           date_trunc('month', expirado_em at time zone 'Europe/Lisbon')::date    as mes_expirou,
           date_trunc('month', reembolsado_em at time zone 'Europe/Lisbon')::date as mes_reembolso
      from public.cartoes_presente
     where pago_em is not null
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'mes', to_char(m.mes, 'YYYY-MM'),
           'vendidos_n',        (select count(*) from c where c.mes_pago = m.mes),
           'vendidos_cents',    (select coalesce(sum(valor_cents), 0) from c where c.mes_pago = m.mes),
           'resgatados_n',      (select count(*) from c where c.estado = 'resgatado' and c.mes_resgate = m.mes),
           'resgatados_cents',  (select coalesce(sum(valor_cents), 0) from c where c.estado = 'resgatado' and c.mes_resgate = m.mes),
           'expirados_n',       (select count(*) from c where c.estado = 'expirado' and c.mes_expirou = m.mes),
           'expirados_cents',   (select coalesce(sum(valor_cents), 0) from c where c.estado = 'expirado' and c.mes_expirou = m.mes),
           'reembolsados_n',    (select count(*) from c where c.estado = 'reembolsado' and c.mes_reembolso = m.mes),
           'reembolsados_cents',(select coalesce(sum(valor_cents), 0) from c where c.estado = 'reembolsado' and c.mes_reembolso = m.mes),
           'por_resgatar_n',    (select count(*) from c where c.estado = 'pago' and c.mes_pago = m.mes),
           'por_resgatar_cents',(select coalesce(sum(valor_cents), 0) from c where c.estado = 'pago' and c.mes_pago = m.mes)
         ) order by m.mes desc), '[]'::jsonb)
    into v_linhas
    from meses m;

  select jsonb_build_object(
           'por_resgatar_n',      count(*) filter (where estado = 'pago'),
           'por_resgatar_cents',  coalesce(sum(valor_cents) filter (where estado = 'pago'), 0),
           'vendidos_n',          count(*) filter (where pago_em is not null),
           'vendidos_cents',      coalesce(sum(valor_cents) filter (where pago_em is not null), 0),
           'resgatados_n',        count(*) filter (where estado = 'resgatado'),
           'resgatados_cents',    coalesce(sum(valor_cents) filter (where estado = 'resgatado'), 0),
           'expirados_n',         count(*) filter (where estado = 'expirado'),
           'expirados_cents',     coalesce(sum(valor_cents) filter (where estado = 'expirado'), 0),
           'reembolsados_n',      count(*) filter (where estado = 'reembolsado'),
           'reembolsados_cents',  coalesce(sum(valor_cents) filter (where estado = 'reembolsado'), 0),
           'reembolsos_por_aprovar_n', count(*) filter (where estado = 'pago' and reembolso_pedido_em is not null))
    into v_total
    from public.cartoes_presente;

  return jsonb_build_object('meses', v_linhas, 'total', v_total);
end;
$$;
revoke all on function public.admin_cartoes_presente_resumo(integer) from public, anon;
grant execute on function public.admin_cartoes_presente_resumo(integer) to authenticated;

create or replace function public.admin_cartoes_presente_listar(
  p_estado text default null,
  p_limite integer default 100
)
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
      select c.criado_em,
             jsonb_build_object(
               'id', c.id,
               'codigo_fim', c.codigo_fim,
               'valor_cents', c.valor_cents,
               'estado', c.estado,
               'metodo', c.metodo,
               'comprador', coalesce(uc.name, uc.email),
               'resgatado_por', coalesce(ur.name, ur.email),
               'criado_em', c.criado_em,
               'pago_em', c.pago_em,
               'expira_em', c.expira_em,
               'resgatado_em', c.resgatado_em,
               'reembolso_pedido_em', c.reembolso_pedido_em) as linha
        from public.cartoes_presente c
        left join public.users uc on uc.id = c.comprador_id
        left join public.users ur on ur.id = c.resgatado_por
       where p_estado is null
          or c.estado = p_estado
          or (p_estado = 'reembolso_por_aprovar' and c.estado = 'pago' and c.reembolso_pedido_em is not null)
       order by c.criado_em desc
       limit greatest(1, least(coalesce(p_limite, 100), 500))
    ) x;
  return v_out;
end;
$$;
revoke all on function public.admin_cartoes_presente_listar(text, integer) from public, anon;
grant execute on function public.admin_cartoes_presente_listar(text, integer) to authenticated;

create or replace function public.admin_cartao_presente_ver(p_id uuid)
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
  select jsonb_build_object(
           'id', c.id,
           'codigo_fim', c.codigo_fim,
           'valor_cents', c.valor_cents,
           'estado', c.estado,
           'metodo', c.metodo,
           'payment_intent_id', c.payment_intent_id,
           'stripe_account', c.stripe_account,
           'comprador_id', c.comprador_id,
           'comprador', coalesce(uc.name, uc.email),
           'para_nome', c.para_nome,
           'tem_mensagem', c.mensagem is not null,
           'criado_em', c.criado_em,
           'pago_em', c.pago_em,
           'expira_em', c.expira_em,
           'resgatado_em', c.resgatado_em,
           'resgatado_por_id', c.resgatado_por,
           'resgatado_por', coalesce(ur.name, ur.email),
           'expirado_em', c.expirado_em,
           'cancelado_em', c.cancelado_em,
           'cancelado_motivo', c.cancelado_motivo,
           'reembolso_pedido_em', c.reembolso_pedido_em,
           'reembolso_motivo', c.reembolso_motivo,
           'reembolsado_em', c.reembolsado_em,
           'reembolso_referencia', c.reembolso_referencia,
           'linha_carteira', (select jsonb_build_object('id', t.id, 'amount_cents', t.amount_cents, 'created_at', t.created_at)
                                from public.wallet_transactions t
                               where t.idempotency_key = 'gift_card:' || c.id::text))
    into v_out
    from public.cartoes_presente c
    left join public.users uc on uc.id = c.comprador_id
    left join public.users ur on ur.id = c.resgatado_por
   where c.id = p_id;
  if v_out is null then
    raise exception 'CARTAO_NAO_ENCONTRADO';
  end if;
  return v_out;
end;
$$;
revoke all on function public.admin_cartao_presente_ver(uuid) from public, anon;
grant execute on function public.admin_cartao_presente_ver(uuid) to authenticated;

-- Anular/reembolsar: REGISTA o pedido e pára o cartão (ninguém o resgata
-- enquanto o pedido estiver aberto). NÃO chama a Stripe: fica por aprovar.
create or replace function public.admin_cartao_presente_pedir_reembolso(p_id uuid, p_motivo text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_uid uuid := auth.uid();
  v_c   public.cartoes_presente%rowtype;
  v_mot text := nullif(btrim(coalesce(p_motivo, '')), '');
begin
  if not public.is_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  if v_mot is null or length(v_mot) < 3 then
    raise exception 'MOTIVO_OBRIGATORIO';
  end if;
  select * into v_c from public.cartoes_presente where id = p_id for update;
  if not found then
    raise exception 'CARTAO_NAO_ENCONTRADO';
  end if;
  if v_c.estado <> 'pago' then
    -- Resgatado: o valor já está na carteira de alguém; não se devolve por aqui.
    return jsonb_build_object('ok', false, 'erro', 'estado', 'estado', v_c.estado);
  end if;
  if v_c.reembolso_pedido_em is not null then
    return jsonb_build_object('ok', true, 'ja_estava', true);
  end if;
  update public.cartoes_presente
     set reembolso_pedido_em = now(),
         reembolso_pedido_por = v_uid,
         reembolso_motivo = left(v_mot, 300)
   where id = p_id;
  insert into public.admin_notifications (event_type, severity, entity_type, entity_id, summary, payload, deep_link)
  values ('cartao_presente_reembolso_por_aprovar', 'high', 'cartao_presente', p_id::text,
          'Cartão-presente de ' || to_char(v_c.valor_cents / 100.0, 'FM999990.00') || ' €: reembolso por aprovar (devolver na Stripe e fechar no painel).',
          jsonb_build_object('payment_intent_id', v_c.payment_intent_id, 'stripe_account', v_c.stripe_account,
                             'valor_cents', v_c.valor_cents, 'motivo', v_mot),
          '/admin/cartoes-presente');
  perform public.log_admin_action(
    'cartao_presente_reembolso_pedido'::text, 'cartao_presente'::text, p_id::text,
    jsonb_build_object('valor_cents', v_c.valor_cents, 'motivo', v_mot));
  return jsonb_build_object('ok', true, 'ja_estava', false);
end;
$$;
revoke all on function public.admin_cartao_presente_pedir_reembolso(uuid, text) from public, anon;
grant execute on function public.admin_cartao_presente_pedir_reembolso(uuid, text) to authenticated;

create or replace function public.admin_cartao_presente_cancelar_reembolso(p_id uuid)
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
  update public.cartoes_presente
     set reembolso_pedido_em = null, reembolso_pedido_por = null, reembolso_motivo = null
   where id = p_id
     and estado = 'pago'
     and reembolso_pedido_em is not null;
  get diagnostics v_n = row_count;
  perform public.log_admin_action(
    'cartao_presente_reembolso_cancelado'::text, 'cartao_presente'::text, p_id::text,
    jsonb_build_object('linhas', v_n));
  return jsonb_build_object('ok', v_n = 1);
end;
$$;
revoke all on function public.admin_cartao_presente_cancelar_reembolso(uuid) from public, anon;
grant execute on function public.admin_cartao_presente_cancelar_reembolso(uuid) to authenticated;

-- Depois de o dinheiro ter sido devolvido NA STRIPE (à mão, pelo dono), o admin
-- fecha o pedido com a referência do reembolso (re_…). Só escrituração: esta
-- função não mexe em dinheiro nenhum.
create or replace function public.admin_cartao_presente_fechar_reembolso(p_id uuid, p_referencia text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_c   public.cartoes_presente%rowtype;
  v_ref text := nullif(btrim(coalesce(p_referencia, '')), '');
begin
  if not public.is_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  if v_ref is null or v_ref !~ '^re_[A-Za-z0-9]{6,}$' then
    raise exception 'REFERENCIA_STRIPE_OBRIGATORIA';
  end if;
  select * into v_c from public.cartoes_presente where id = p_id for update;
  if not found then
    raise exception 'CARTAO_NAO_ENCONTRADO';
  end if;
  if v_c.estado = 'reembolsado' then
    return jsonb_build_object('ok', true, 'ja_estava', true);
  end if;
  if v_c.estado <> 'pago' or v_c.reembolso_pedido_em is null then
    return jsonb_build_object('ok', false, 'erro', 'estado', 'estado', v_c.estado);
  end if;
  update public.cartoes_presente
     set estado = 'reembolsado', reembolsado_em = now(), reembolso_referencia = v_ref
   where id = p_id;
  perform public.log_admin_action(
    'cartao_presente_reembolsado'::text, 'cartao_presente'::text, p_id::text,
    jsonb_build_object('valor_cents', v_c.valor_cents, 'referencia', v_ref));
  return jsonb_build_object('ok', true, 'ja_estava', false);
end;
$$;
revoke all on function public.admin_cartao_presente_fechar_reembolso(uuid, text) from public, anon;
grant execute on function public.admin_cartao_presente_fechar_reembolso(uuid, text) to authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- Cron (só onde o pg_cron existe; reagendar é seguro).
-- ════════════════════════════════════════════════════════════════════════════
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'cron') then
    perform cron.unschedule(jobname) from cron.job
     where jobname in ('cartao-presente-expirar', 'cartao-presente-confirmar-pendentes', 'presentes-rgpd-limpeza');
    perform cron.schedule('cartao-presente-expirar', '7 4 * * *',
      'select public.cartao_presente_expirar()');
    perform cron.schedule('cartao-presente-confirmar-pendentes', '*/15 * * * *',
      'select public.cartao_presente_cron_confirmar()');
    perform cron.schedule('presentes-rgpd-limpeza', '23 4 * * *',
      'select public.presente_limpar_dados_antigos()');
  end if;
end $$;

-- ════════════════════════════════════════════════════════════════════════════
-- PROVA EM ROLLBACK (para correr em produção DEPOIS de aplicar; não deixa nada
-- escrito: acaba sempre em exceção, que desfaz tudo). Descomentar e correr.
-- Precisa de duas contas reais: trocar os dois uuid (comprador e quem resgata).
-- ════════════════════════════════════════════════════════════════════════════
-- do $prova$
-- declare
--   v_comprador uuid := '00000000-0000-0000-0000-000000000000';  -- <- trocar
--   v_recebe    uuid := '00000000-0000-0000-0000-000000000000';  -- <- trocar
--   v_antes     integer;
--   v_depois    integer;
--   v_c         jsonb;
--   v_r1        jsonb;
--   v_r2        jsonb;
--   v_exp       jsonb;
--   v_errado    jsonb;
--   v_bloq      jsonb;
--   v_linhas    integer;
-- begin
--   update public.platform_settings set value = 'true'::jsonb where key = 'feature_cartao_presente';
--   select coalesce((select free_balance_cents from public.client_wallets where user_id = v_recebe), 0) into v_antes;
--
--   -- 1) cartão de 5 € criado e marcado pago (como a Edge faz depois de ler a Stripe)
--   v_c := public.cartao_presente_criar(v_comprador, 500, 'card', 'Prova', 'prova em rollback');
--   perform public.cartao_presente_ligar_pagamento((v_c->>'id')::uuid, 'pi_prova_rollback_b14', 'empresa');
--   perform public.cartao_presente_marcar_pago((v_c->>'id')::uuid, 'pi_prova_rollback_b14', 500);
--
--   -- 2) quem recebe resgata: +500 uma vez; a segunda vez é recusada
--   perform set_config('request.jwt.claim.sub', v_recebe::text, true);
--   perform set_config('request.jwt.claims', json_build_object('sub', v_recebe, 'role', 'authenticated')::text, true);
--   v_r1 := public.cartao_presente_resgatar(v_c->>'codigo');
--   v_r2 := public.cartao_presente_resgatar(v_c->>'codigo');
--   select coalesce((select free_balance_cents from public.client_wallets where user_id = v_recebe), 0) into v_depois;
--   select count(*) into v_linhas from public.wallet_transactions
--    where idempotency_key = 'gift_card:' || (v_c->>'id');
--
--   -- 3) cartão expirado é recusado
--   v_exp := public.cartao_presente_criar(v_comprador, 500, 'card', null, null);
--   perform public.cartao_presente_ligar_pagamento((v_exp->>'id')::uuid, 'pi_prova_rollback_b14_exp', 'empresa');
--   perform public.cartao_presente_marcar_pago((v_exp->>'id')::uuid, 'pi_prova_rollback_b14_exp', 500);
--   update public.cartoes_presente set expira_em = now() - interval '1 day' where id = (v_exp->>'id')::uuid;
--   v_exp := public.cartao_presente_resgatar(v_exp->>'codigo');
--
--   -- 4) código errado até bloquear
--   for i in 1..public._b14_cfg_int('cartao_presente_tentativas_hora', 5) loop
--     v_errado := public.cartao_presente_resgatar('AAAAAAAAAAAAAAAAAAAA');
--   end loop;
--   v_bloq := public.cartao_presente_resgatar('AAAAAAAAAAAAAAAAAAAA');
--
--   raise exception 'RESULT % | resgate1=% | resgate2=% | saldo antes=% depois=% (esperado +500) | linhas na carteira=% (esperado 1) | expirado=% | errado=% | depois de N erros=%',
--     case when (v_r1->>'ok')::boolean and v_depois - v_antes = 500 and v_linhas = 1
--               and v_r2->>'erro' = 'ja_resgatado' and v_exp->>'erro' = 'expirado'
--               and v_errado->>'erro' = 'codigo_invalido' and v_bloq->>'erro' = 'bloqueado'
--          then 'TUDO CERTO' else 'FALHOU' end,
--     v_r1, v_r2, v_antes, v_depois, v_linhas, v_exp, v_errado, v_bloq;
-- end
-- $prova$;
