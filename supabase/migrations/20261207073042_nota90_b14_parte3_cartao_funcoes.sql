-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b14_parte3_cartao_funcoes.sql (texto igual ao de produção).
-- PROPOSTA — nota-90-2026-12-05 · bloco B14 · Presente e cartão-presente
-- VERSÃO SEM APAGAR NADA (06/12/2026, ordem da Claude.ai das 21:15) · PARTE 3 de 4: funções do cartão-presente
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO (parte B, cartão-presente). NÃO APLICADA.
-- Autorização: Danilo, 05/12/2026 10:02, "Eu autorizo fazer o que mexe com o
-- dinheiro aí", só com os valores do bloco (10, 20, 50 € ou valor livre entre
-- 5 € e 150 €; validade 24 meses). Interruptores nascem DESLIGADOS.
--
-- ESTA PARTE
--   As funções do cartão-presente (servidor, cliente, crons e painel). O resgate
--   credita pela wallet_credit_gift_card da parte 2. Nenhuma função que já exista muda.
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
  -- Contas de demonstração (as das lojas de apps e de testes; is_demo_user é a
  -- função oficial que o extrato do dono usa para as deixar de fora): não compram.
  if public.is_demo_user(p_comprador) then
    return jsonb_build_object('ok', false, 'erro', 'conta_demonstracao');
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
  -- Dinheiro devolvido ou contestado direto na Stripe (B8): nunca se resgata.
  if p_c.stripe_devolvido_em is not null then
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
-- wallet_credit_gift_card (parte 2), UMA vez: (1) a linha do cartão fica trancada e só passa de 'pago'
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
  -- Nenhum crédito vai para uma conta de demonstração (o extrato do dono
  -- deixa-as de fora: o dinheiro de um cartão pago desaparecia das contas).
  if public.is_demo_user(v_uid) then
    return jsonb_build_object('ok', false, 'erro', 'conta_demonstracao');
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
    -- Passou o prazo e o cron ainda não o marcou: fica marcado já. Com um
    -- reembolso por decidir fica como está (tal como no cron), senão o admin
    -- deixava de o poder fechar como devolvido.
    if v_recusa = 'expirado' and v_c.estado = 'pago' and v_c.reembolso_pedido_em is null then
      update public.cartoes_presente
         set estado = 'expirado', expirado_em = now()
       where id = v_c.id;
    end if;
    return jsonb_build_object(
      'ok', false, 'erro', v_recusa,
      'resgatado_por_mim', v_c.estado = 'resgatado' and v_c.resgatado_por = v_uid);
  end if;

  v_res := public.wallet_credit_gift_card(
    v_uid, v_c.valor_cents,
    'Cartão-presente Bora ····' || v_c.codigo_fim,
    'gift_card:' || v_c.id::text);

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
               'reembolso_pedido_em', c.reembolso_pedido_em,
               'stripe_devolvido_em', c.stripe_devolvido_em,
               'stripe_devolvido_cents', c.stripe_devolvido_cents,
               'stripe_devolvido_motivo', c.stripe_devolvido_motivo) as linha
        from public.cartoes_presente c
        left join public.users uc on uc.id = c.comprador_id
        left join public.users ur on ur.id = c.resgatado_por
       where p_estado is null
          or c.estado = p_estado
          or (p_estado = 'reembolso_por_aprovar' and c.estado = 'pago' and c.reembolso_pedido_em is not null)
          or (p_estado = 'devolvido_stripe' and c.stripe_devolvido_em is not null)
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
           'stripe_devolvido_em', c.stripe_devolvido_em,
           'stripe_devolvido_cents', c.stripe_devolvido_cents,
           'stripe_devolvido_motivo', c.stripe_devolvido_motivo,
           'stripe_verificado_em', c.stripe_verificado_em,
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
  -- B8: se a Stripe já devolveu (ou o banco contestou), destravar pagava duas vezes.
  if exists (select 1 from public.cartoes_presente where id = p_id and stripe_devolvido_em is not null) then
    return jsonb_build_object('ok', false, 'erro', 'devolvido_na_stripe');
  end if;
  update public.cartoes_presente
     set reembolso_pedido_em = null, reembolso_pedido_por = null, reembolso_motivo = null
   where id = p_id
     and estado = 'pago'
     and reembolso_pedido_em is not null
     and stripe_devolvido_em is null;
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
  if v_ref is null or v_ref !~ '^(re|dp)_[A-Za-z0-9]{6,}$' then
    raise exception 'REFERENCIA_STRIPE_OBRIGATORIA';
  end if;
  select * into v_c from public.cartoes_presente where id = p_id for update;
  if not found then
    raise exception 'CARTAO_NAO_ENCONTRADO';
  end if;
  -- B8: a referência de uma contestação (dp_…) só serve quando a ronda viu uma
  -- contestação neste cartão; o resto fecha-se sempre com a devolução (re_…).
  if v_ref like 'dp\_%' and v_c.stripe_devolvido_motivo is distinct from 'contestacao' then
    raise exception 'REFERENCIA_STRIPE_OBRIGATORIA';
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
-- B8. Devolução ou contestação feita DIRETO na Stripe (correção de 06/12/2026).
-- O stripe-webhook é zona protegida e não foi tocado. Em vez dele, a Edge
-- cartao-presente-confirmar (modo 'devolucoes', cron de hora a hora) LÊ na Stripe
-- o pagamento de cada cartão e chama esta função com o que viu.
-- Esta função NÃO mexe em dinheiro: não credita, não debita, não devolve. Só
-- trava o cartão (para ninguém o resgatar depois de o dinheiro ter voltado ao
-- comprador) e avisa o painel.
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.cartao_presente_stripe_devolvido(
  p_id                 uuid,
  p_payment_intent_id  text,
  p_devolvido_cents    integer,
  p_motivo             text
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_c        public.cartoes_presente%rowtype;
  v_primeira boolean;
  v_acao     text;
  v_cents    integer;
  v_aviso    text;
begin
  select * into v_c from public.cartoes_presente where id = p_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'nao_encontrado');
  end if;
  if v_c.payment_intent_id is null or v_c.payment_intent_id is distinct from p_payment_intent_id then
    return jsonb_build_object('ok', false, 'erro', 'pagamento_errado');
  end if;
  if v_c.estado not in ('pago', 'resgatado', 'expirado', 'reembolsado') then
    return jsonb_build_object('ok', false, 'erro', 'estado', 'estado', v_c.estado);
  end if;

  if coalesce(p_devolvido_cents, 0) <= 0 then
    -- Nada devolvido: só fica a hora da verificação (a ronda vai rodando pelos cartões).
    update public.cartoes_presente set stripe_verificado_em = now() where id = p_id;
    return jsonb_build_object('ok', true, 'acao', 'nada', 'estado', v_c.estado);
  end if;
  if p_motivo is null or p_motivo not in ('reembolso', 'contestacao') then
    return jsonb_build_object('ok', false, 'erro', 'motivo_invalido');
  end if;

  v_primeira := v_c.stripe_devolvido_em is null;
  v_cents := least(p_devolvido_cents, v_c.valor_cents);
  update public.cartoes_presente
     set stripe_verificado_em    = now(),
         stripe_devolvido_em     = coalesce(stripe_devolvido_em, now()),
         stripe_devolvido_cents  = greatest(coalesce(stripe_devolvido_cents, 0), v_cents),
         stripe_devolvido_motivo = case when p_motivo = 'contestacao' then 'contestacao'
                                        else coalesce(stripe_devolvido_motivo, p_motivo) end
   where id = p_id;

  if v_c.estado = 'pago' and v_c.reembolso_pedido_em is null then
    -- Por resgatar e sem ninguém ter pedido a devolução no painel: TRAVA já.
    update public.cartoes_presente
       set reembolso_pedido_em = now(),
           reembolso_pedido_por = null,
           reembolso_motivo = 'Stripe: ' || p_motivo || ' de ' || to_char(v_cents / 100.0, 'FM999990.00')
                              || ' € feito fora do painel (detetado pela ronda)'
     where id = p_id;
    v_acao := 'travado';
    v_aviso := 'Cartão-presente de ' || to_char(v_c.valor_cents / 100.0, 'FM999990.00') || ' €: '
               || case when p_motivo = 'contestacao' then 'o banco CONTESTOU o pagamento' else 'o dinheiro foi devolvido na Stripe' end
               || ' sem passar pelo painel. O cartão ficou TRAVADO (ninguém o resgata). Fechar como devolvido com a referência re_… ou ver a contestação.';
  elsif v_c.estado = 'pago' then
    -- Devolução pedida no painel e já feita na Stripe: é o caminho normal. Sem aviso.
    v_acao := 'ja_travado';
  elsif v_c.estado = 'resgatado' then
    v_acao := 'ja_resgatado';
    v_aviso := 'Cartão-presente de ' || to_char(v_c.valor_cents / 100.0, 'FM999990.00') || ' € JÁ RESGATADO: '
               || case when p_motivo = 'contestacao' then 'o banco contestou o pagamento' else 'o dinheiro foi devolvido na Stripe' end
               || '. O saldo está na Carteira de quem resgatou. Tirar saldo é decisão do dono (não se faz sozinho).';
  else
    -- expirado ou reembolsado: ninguém o pode resgatar; só fica registado.
    v_acao := 'registado';
  end if;

  if v_primeira and v_aviso is not null then
    insert into public.admin_notifications (event_type, severity, entity_type, entity_id, summary, payload, deep_link)
    values ('cartao_presente_devolvido_na_stripe', 'critical', 'cartao_presente', p_id::text, v_aviso,
            jsonb_build_object('payment_intent_id', v_c.payment_intent_id, 'stripe_account', v_c.stripe_account,
                               'valor_cents', v_c.valor_cents, 'devolvido_cents', v_cents, 'motivo', p_motivo,
                               'estado', v_c.estado, 'resgatado_por', v_c.resgatado_por),
            '/admin/cartoes-presente');
  end if;
  return jsonb_build_object('ok', true, 'acao', v_acao, 'estado', v_c.estado, 'primeira_vez', v_primeira);
end;
$$;
revoke all on function public.cartao_presente_stripe_devolvido(uuid, text, integer, text) from public, anon, authenticated;
grant execute on function public.cartao_presente_stripe_devolvido(uuid, text, integer, text) to service_role;

-- Cron de hora a hora: chama a Edge em modo 'devolucoes' (só se houver cartões
-- pagos, resgatados ou expirados nos últimos 180 dias, o prazo de contestação dos bancos).
create or replace function public.cartao_presente_cron_devolucoes()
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
                  where estado in ('pago', 'resgatado', 'expirado')
                    and payment_intent_id is not null
                    and stripe_devolvido_em is null
                    and pago_em > now() - interval '180 days') then
    return null;
  end if;
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'project_url' limit 1;
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'service_role_key' limit 1;
  if v_url is null or v_key is null then
    raise warning '[cartao_presente_cron_devolucoes] segredos do vault em falta';
    return null;
  end if;
  select net.http_post(
    url := v_url || '/functions/v1/cartao-presente-confirmar',
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_key),
    body := '{"modo":"devolucoes"}'::jsonb,
    timeout_milliseconds := 55000
  ) into v_req;
  return v_req;
end;
$$;
revoke all on function public.cartao_presente_cron_devolucoes() from public, anon, authenticated;
