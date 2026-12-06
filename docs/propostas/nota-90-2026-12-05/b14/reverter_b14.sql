-- B14 · REVERTER a PROPOSTA_20261205_nota90_b14_presente_cartao.sql
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO. NÃO APLICADO. Quem corre é o dono, e só
-- se quiser tirar o bloco B14 da base. Para PARAR a venda e o resgate não é
-- preciso nada disto: basta desligar feature_cartao_presente no painel.
--
-- O que faz, por ordem:
--   0. RECUSA correr se houver cartões pagos por resgatar (é dinheiro de
--      clientes: primeiro devolve-se ou deixa-se resgatar, um a um, no painel).
--   1. Desliga os dois interruptores e pára os 4 crons.
--   2. Apaga as funções do bloco. _cartao_presente_recusa sai ANTES da tabela
--      cartoes_presente (usa o tipo da linha; sem isto o drop da tabela falha).
--   3. Apaga as 3 tabelas (com elas vão os dados de quem recebeu presentes).
--   4. Carteira: as linhas 'gift_card' de wallet_transactions NUNCA se apagam.
--      Só se não houver nenhuma é que a função wallet_credit_generic volta à
--      de 5 parâmetros (cópia fiel da que estava em produção a 05/12/2026, com
--      as MESMAS permissões: só postgres e service_role) e 'gift_card' sai da
--      lista de tipos. Havendo linhas, a função de 6 parâmetros fica (não faz
--      mal a ninguém: só o servidor a chama) e o script diz isso.
--   As 13 definições de platform_settings ficam (desligadas): não fazem nada
--   sem as funções. Para as tirar: delete from public.platform_settings where
--   key like 'cartao_presente_%' or key like 'presente_%'
--   or key in ('feature_cartao_presente', 'feature_enviar_presente');
--
-- Provado na base local por correr_prova.sh (aplica, reverte, compara com o
-- estado de antes, volta a aplicar).

-- 0. Trava: dinheiro de clientes por resolver.
do $$
declare
  v_n integer := 0;
  v_cents bigint := 0;
begin
  if to_regclass('public.cartoes_presente') is not null then
    execute $q$select count(*), coalesce(sum(valor_cents), 0) from public.cartoes_presente where estado = 'pago'$q$
       into v_n, v_cents;
  end if;
  if v_n > 0 then
    raise exception 'REVERTER B14 RECUSADO: há % cartões pagos por resgatar (% cêntimos de clientes). Devolver ou deixar resgatar primeiro.', v_n, v_cents;
  end if;
end $$;

-- 1. Interruptores e crons.
update public.platform_settings set value = 'false'::jsonb, updated_at = now()
 where key in ('feature_cartao_presente', 'feature_enviar_presente')
   and value is distinct from 'false'::jsonb;

do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'cron') then
    perform cron.unschedule(jobname) from cron.job
     where jobname in ('cartao-presente-expirar', 'cartao-presente-confirmar-pendentes', 'presentes-rgpd-limpeza',
                       'cartao-presente-devolucoes-stripe');
  end if;
end $$;

-- 2. Funções (painel, crons, cliente, servidor, presente, auxiliares).
drop function if exists public.admin_cartao_presente_fechar_reembolso(uuid, text);
drop function if exists public.admin_cartao_presente_cancelar_reembolso(uuid);
drop function if exists public.admin_cartao_presente_pedir_reembolso(uuid, text);
drop function if exists public.admin_cartao_presente_ver(uuid);
drop function if exists public.admin_cartoes_presente_listar(text, integer);
drop function if exists public.admin_cartoes_presente_resumo(integer);
drop function if exists public.cartao_presente_cron_devolucoes();
drop function if exists public.cartao_presente_stripe_devolvido(uuid, text, integer, text);
drop function if exists public.cartao_presente_cron_confirmar();
drop function if exists public.cartao_presente_expirar();
drop function if exists public.cartao_presente_regenerar_codigo(uuid);
drop function if exists public.cartoes_presente_meus();
drop function if exists public.cartao_presente_resgatar(text);
drop function if exists public.cartao_presente_ver(text);
drop function if exists public.cartao_presente_marcar_cancelado(uuid, text);
drop function if exists public.cartao_presente_marcar_pago(uuid, text, integer);
drop function if exists public.cartao_presente_ligar_pagamento(uuid, text, text);
drop function if exists public.cartao_presente_criar(uuid, integer, text, text, text);
drop function if exists public.admin_presente_apagar_dados(text);
drop function if exists public.admin_presentes_listar(integer);
drop function if exists public.presente_limpar_dados_antigos();
drop function if exists public.presente_para_estafeta(text);
drop function if exists public.presente_ver(text);
drop function if exists public.presente_meu(text);
drop function if exists public.presente_gravar(text, text, text, text);
-- auxiliares (a que usa o tipo da linha de cartoes_presente só existe com a tabela)
do $$
begin
  if to_regclass('public.cartoes_presente') is not null then
    execute 'drop function if exists public._cartao_presente_recusa(public.cartoes_presente, uuid)';
  end if;
end $$;
drop function if exists public._cartao_presente_falhas(uuid);
drop function if exists public._cartao_presente_url(text);
drop function if exists public._cartao_presente_gerar_codigo();
drop function if exists public._cartao_presente_hash(text);
drop function if exists public._cartao_presente_normalizar(text);
drop function if exists public._presente_telefone(text);
drop function if exists public._b14_primeiro_nome(text);
drop function if exists public._b14_cfg_txt(text, text);
drop function if exists public._b14_cfg_bool(text, boolean);
drop function if exists public._b14_cfg_int(text, integer);

-- 3. Tabelas.
drop table if exists public.cartao_presente_tentativas;
drop table if exists public.cartoes_presente;
drop table if exists public.pedido_presentes;

-- 4. Carteira: só volta atrás se nunca se creditou um cartão-presente.
do $$
declare
  v_n   integer;
  v_def text;
begin
  select count(*) into v_n from public.wallet_transactions where kind = 'gift_card';
  if v_n > 0 then
    raise notice 'REVERTER B14: há % linhas gift_card na carteira. A função wallet_credit_generic de 6 parâmetros e o tipo gift_card FICAM (o livro é só de acrescentar).', v_n;
    return;
  end if;

  drop function if exists public.wallet_credit_generic(uuid, integer, text, text, text, text);
  -- Cópia fiel da função que estava em produção a 05/12/2026 (pg_get_functiondef).
  execute $antiga$
CREATE OR REPLACE FUNCTION public.wallet_credit_generic(p_user_id uuid, p_amount_cents integer, p_kind text, p_reason text, p_related_order_id text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF p_amount_cents <= 0 THEN RAISE EXCEPTION 'amount_must_be_positive'; END IF;
  IF p_kind NOT IN ('cashback','referral','admin_grant') THEN
    RAISE EXCEPTION 'invalid_kind: %', p_kind;
  END IF;
  INSERT INTO public.client_wallets (user_id, free_balance_cents, updated_at)
  VALUES (p_user_id, p_amount_cents, now())
  ON CONFLICT (user_id) DO UPDATE
    SET free_balance_cents = public.client_wallets.free_balance_cents + EXCLUDED.free_balance_cents,
        updated_at = now();
  INSERT INTO public.wallet_transactions (user_id, amount_cents, kind, reason, related_order_id)
  VALUES (p_user_id, p_amount_cents, p_kind, p_reason, p_related_order_id);
  RETURN jsonb_build_object('success', true, 'credited_cents', p_amount_cents);
END;
$function$
$antiga$;
  -- As permissões de produção: só o servidor. NUNCA "authenticated".
  revoke all on function public.wallet_credit_generic(uuid, integer, text, text, text) from public, anon, authenticated;
  grant execute on function public.wallet_credit_generic(uuid, integer, text, text, text) to service_role;

  select pg_get_constraintdef(c.oid) into v_def
    from pg_constraint c
   where c.conrelid = 'public.wallet_transactions'::regclass
     and c.conname = 'wallet_transactions_kind_check';
  if v_def is not null and position('''gift_card''::text, ' in v_def) > 0 then
    v_def := replace(v_def, '''gift_card''::text, ', '');
    alter table public.wallet_transactions drop constraint wallet_transactions_kind_check;
    execute 'alter table public.wallet_transactions add constraint wallet_transactions_kind_check ' || v_def;
  end if;
end $$;
