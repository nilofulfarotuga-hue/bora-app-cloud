-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b14_parte2_cartao_tabelas_carteira.sql (texto igual ao de produção).
-- PROPOSTA — nota-90-2026-12-05 · bloco B14 · Presente e cartão-presente
-- VERSÃO SEM APAGAR NADA (06/12/2026, ordem da Claude.ai das 21:15) · PARTE 2 de 4: tabelas do cartão-presente e crédito na Carteira
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO (parte B, cartão-presente). NÃO APLICADA.
-- Autorização: Danilo, 05/12/2026 10:02, "Eu autorizo fazer o que mexe com o
-- dinheiro aí", só com os valores do bloco (10, 20, 50 € ou valor livre entre
-- 5 € e 150 €; validade 24 meses). Interruptores nascem DESLIGADOS.
--
-- ESTA PARTE
--   As tabelas cartoes_presente e cartao_presente_tentativas (com RLS) e a função
--   NOVA public.wallet_credit_gift_card, a única que escreve o crédito de um cartão
--   na Carteira. DINHEIRO: só cria; nada é creditado ao aplicar.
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
-- B. CARTÃO-PRESENTE (DINHEIRO)
-- ════════════════════════════════════════════════════════════════════════════

-- B3. O crédito de um cartão resgatado na Carteira Bora (versão SEM mexer na carteira que existe).
--
-- A função oficial wallet_credit_generic(uuid, integer, text, text, text), tal como está
-- em produção (lida a 06/12/2026 com pg_get_functiondef), FICA COMO ESTÁ: não se troca a
-- assinatura, não se muda a lista de tipos, não se mexe na restrição
-- wallet_transactions_kind_check. Em vez disso nasce esta função NOVA, só para o cartão:
--   · escreve com a MESMA lógica da wallet_credit_generic de produção (soma ao
--     client_wallets e acrescenta UMA linha em wallet_transactions; o saldo volta a ser
--     recalculado pelos gatilhos que lá estão: trg_wallet_tx_aa_before_insert e
--     trg_wallet_tx_zz_sync_balance);
--   · a linha leva o tipo 'adjustment' (um dos 13 que a restrição de hoje já aceita; o
--     tipo 'gift_card' não existe na lista e acrescentá-lo obrigava a apagar e recriar a
--     restrição) e a chave única 'gift_card:<id do cartão>' em idempotency_key (UNIQUE);
--     o motivo diz "Cartão-presente Bora ····XXXX". Para o contabilista, um cartão
--     resgatado é a linha com idempotency_key a começar por 'gift_card:';
--   · a chave é OBRIGATÓRIA e tem de começar por 'gift_card:';
--   · a mesma chave duas vezes (mesmo ao mesmo tempo) credita UMA vez só: a segunda
--     chamada devolve already_credited e não escreve nada.
-- Só o servidor a chama: as funções SECURITY DEFINER desta proposta chamam-na como dono;
-- fica fechada a anon e authenticated (função NOVA, nasce fechada).
create or replace function public.wallet_credit_gift_card(
  p_user_id          uuid,
  p_amount_cents     integer,
  p_reason           text,
  p_idempotency_key  text
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_chave text := nullif(btrim(coalesce(p_idempotency_key, '')), '');
begin
  if p_user_id is null then raise exception 'user_required'; end if;
  if p_amount_cents is null or p_amount_cents <= 0 then raise exception 'amount_must_be_positive'; end if;
  if v_chave is null then raise exception 'idempotency_key_required'; end if;
  if v_chave not like 'gift_card:_%' then raise exception 'idempotency_key_must_start_with_gift_card'; end if;
  if exists (select 1 from public.wallet_transactions where idempotency_key = v_chave) then
    return jsonb_build_object('success', true, 'already_credited', true, 'credited_cents', 0);
  end if;
  begin
    -- O mesmo que a wallet_credit_generic de produção faz, mais a chave na linha.
    insert into public.client_wallets (user_id, free_balance_cents, updated_at)
    values (p_user_id, p_amount_cents, now())
    on conflict (user_id) do update
      set free_balance_cents = public.client_wallets.free_balance_cents + excluded.free_balance_cents,
          updated_at = now();
    insert into public.wallet_transactions (user_id, amount_cents, kind, reason, related_order_id, idempotency_key)
    values (p_user_id, p_amount_cents, 'adjustment', p_reason, null, v_chave);
  exception when unique_violation then
    -- Outra chamada com a mesma chave ganhou a corrida: nada desta fica escrito.
    return jsonb_build_object('success', true, 'already_credited', true, 'credited_cents', 0);
  end;
  return jsonb_build_object('success', true, 'credited_cents', p_amount_cents);
end;
$$;
revoke all on function public.wallet_credit_gift_card(uuid, integer, text, text) from public, anon, authenticated;
grant execute on function public.wallet_credit_gift_card(uuid, integer, text, text) to service_role;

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
-- B8. Devolução/contestação vista na Stripe (sem passar pelo painel). Só a escreve
-- cartao_presente_stripe_devolvido (service_role, chamada pela Edge que lê a Stripe).
alter table public.cartoes_presente
  add column if not exists stripe_devolvido_em     timestamptz,
  add column if not exists stripe_devolvido_cents  integer,
  add column if not exists stripe_devolvido_motivo text,
  add column if not exists stripe_verificado_em    timestamptz;
comment on column public.cartoes_presente.stripe_devolvido_em is
  'nota-90 B14/B8: quando a ronda viu na Stripe dinheiro devolvido ou contestação deste pagamento. Com isto preenchido o cartão nunca mais se resgata nem se destrava.';
create index if not exists cartoes_presente_comprador_idx on public.cartoes_presente (comprador_id, criado_em desc);
create index if not exists cartoes_presente_estado_idx on public.cartoes_presente (estado, criado_em);

alter table public.cartoes_presente enable row level security;
revoke all on public.cartoes_presente from public, anon, authenticated;
grant select on public.cartoes_presente to authenticated;

do $pol$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'cartoes_presente' and policyname = 'cartoes_presente_le_comprador') then
    create policy cartoes_presente_le_comprador on public.cartoes_presente
      for select to authenticated
      using (comprador_id = auth.uid());
  end if;
end $pol$;

do $pol$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'cartoes_presente' and policyname = 'cartoes_presente_le_quem_resgatou') then
    create policy cartoes_presente_le_quem_resgatou on public.cartoes_presente
      for select to authenticated
      using (resgatado_por = auth.uid());
  end if;
end $pol$;

do $pol$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'cartoes_presente' and policyname = 'cartoes_presente_le_admin') then
    create policy cartoes_presente_le_admin on public.cartoes_presente
      for select to authenticated
      using (public.is_admin());
  end if;
end $pol$;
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
revoke all on public.cartao_presente_tentativas from public, anon, authenticated;
grant select on public.cartao_presente_tentativas to authenticated;

do $pol$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'cartao_presente_tentativas' and policyname = 'cartao_presente_tentativas_le_admin') then
    create policy cartao_presente_tentativas_le_admin on public.cartao_presente_tentativas
      for select to authenticated
      using (public.is_admin());
  end if;
end $pol$;

-- Código de resgate: 20 caracteres de um alfabeto de 32 sem 0/O/1/I (100 bits ao acaso).
